require "set"
require "./catalog"
require "./introspection"
require "./ddl"

module SugarORM
  # Compares the declared schema with a live catalog. It derives only changes
  # that keep data and running code safe; anything else becomes a Halt that
  # explains the risk and the remedy.
  module Differ
    record CreateTable, table : Catalog::Table
    record AddColumn, table : String, column : Catalog::Column
    record RenameColumn, table : String, from : String, to : String
    record DropColumn, table : String, column : String, explicit : Bool
    record AlterNull, table : String, column : String, nullable : Bool
    record AlterDefault, table : String, column : String, default : String?
    # `checked`: an AssertDateText ran first, so the retype is deliberate (ADR 0007).
    record AlterType, table : String, column : String, sql_type : String, checked : Bool = false
    # Raises, naming the rows it found, unless every value of the text column is a
    # calendar day written YYYY-MM-DD; it runs before the column becomes a date.
    record AssertDateText, table : String, column : String
    record AddIndex, table : String, index : Catalog::Index, concurrently : Bool
    record DropIndex, table : String, name : String
    record RenameIndex, table : String, from : String, to : String
    record AddForeignKey, table : String, foreign_key : Catalog::ForeignKey, not_valid : Bool
    record ValidateConstraint, table : String, name : String
    record DropForeignKey, table : String, name : String
    record AddCheck, table : String, check : Catalog::Check, not_valid : Bool
    record DropCheck, table : String, name : String

    alias Operation = CreateTable | AddColumn | RenameColumn | DropColumn |
                      AlterNull | AlterDefault | AlterType | AssertDateText |
                      AddIndex | DropIndex | RenameIndex |
                      AddForeignKey | ValidateConstraint | DropForeignKey |
                      AddCheck | DropCheck

    # The column types of the one retype the differ derives instead of halting.
    TEXT = "text"
    DATE = "date"

    # A changed index is built under this suffix first, then renamed.
    SWAP_SUFFIX = "_swap"

    # Unique indexes a plan builds CONCURRENTLY, by table and sorted columns.
    alias OnlineIndexes = Hash({String, Array(String)}, Catalog::Index)

    # The Crystal type a halt suggests for a column's SQL type.
    CRYSTAL_TYPES = {
      "text"                     => "String",
      "integer"                  => "Int32",
      "bigint"                   => "Int64",
      "boolean"                  => "Bool",
      "double precision"         => "Float64",
      "timestamp with time zone" => "Time",
      "uuid"                     => "UUID",
    }

    # `--dev-override` turns an overridable halt into its operation.
    record Halt,
      subject : String,
      message : String,
      remediation : String,
      overridable : Bool = true do
      def to_s(io : IO) : Nil
        io << "HALT " << subject << ": " << message << "\n  Remediation: " << remediation
      end

      # MRDP; `subject` is `table.column` or an index name.
      def to_mrdp(io : IO) : Nil
        io << "ERR DIFF_HALT at " << subject << '\n'
        io << "MSG: " << message << '\n'
        io << "FIX: " << remediation << '\n'
      end
    end

    class Plan
      # Statements for one transactional migration.
      getter transactional = [] of Operation
      # CONCURRENTLY index changes and constraint validation on existing
      # tables, for a separate migration that runs in autocommit.
      getter online = [] of Operation
      getter halts = [] of Halt
      getter overridden = [] of Halt
      # Ignored tables and catalog objects a schema cannot declare.
      getter notes = [] of String

      def empty? : Bool
        @transactional.empty? && @online.empty?
      end

      def clean? : Bool
        empty? && @halts.empty?
      end

      def to_s(io : IO) : Nil
        DDL.statements(@transactional + @online).each do |sql|
          sql.each_line { |line| io << "  " << line << '\n' }
        end
        @halts.each { |halt| io << halt << '\n' }
      end
    end

    def self.diff(declared : Array(Catalog::Table),
                  snapshot : Introspection::Snapshot,
                  dev_override : Bool = false) : Plan
      plan = diff(declared, snapshot.tables, dev_override)
      snapshot.invalid_indexes.each { |index| plan.halts << invalid_index(index) }
      plan.notes.concat(snapshot.skipped)
      plan
    end

    def self.diff(declared : Array(Catalog::Table),
                  actual : Array(Catalog::Table),
                  dev_override : Bool = false) : Plan
      plan = Plan.new
      existing = actual.index_by(&.name)
      names = declared.map(&.name).to_set
      actual.each do |table|
        if table.name.starts_with?("caramel_")
          plan.notes << "ignored table #{table.name} (owned by Caramel)"
        elsif !names.includes?(table.name)
          plan.notes << "ignored table #{table.name} (no schema declares it)"
        end
      end
      create(declared.reject { |table| existing.has_key?(table.name) }, plan)
      constraint_drops = [] of Operation
      declared.each do |table|
        existing[table.name]?.try do |current|
          alter(table, current, plan, dev_override, constraint_drops)
        end
      end
      plan.transactional[0, 0] = constraint_drops
      halt_keys_awaiting_online_indexes(plan)
      plan
    end

    # New tables are empty, so their indexes and foreign keys are built inline.
    # Tables are ordered so each one follows the new tables it references; a
    # reference cycle falls back to constraints added after every table. A
    # composite key on its own table waits for the table's unique indexes.
    private def self.create(tables : Array(Catalog::Table), plan : Plan) : Nil
      pending = tables.dup
      deferred = [] of Operation
      waiting = ->(table : Catalog::Table, key : Catalog::ForeignKey) do
        target = key.references_table
        target != table.name && pending.any? { |other| other.name == target }
      end
      until pending.empty?
        ready = pending.find do |candidate|
          candidate.foreign_keys.none? { |key| waiting.call(candidate, key) }
        end
        table = ready || pending.first
        later, inline = table.foreign_keys.partition do |key|
          waiting.call(table, key) || composite_self_reference?(table, key)
        end
        pending.delete(table)
        created = table.copy_with(
          foreign_keys: inline,
          indexes: [] of Catalog::Index,
          drops: [] of String,
        )
        plan.transactional << CreateTable.new(created)
        table.indexes.each do |index|
          plan.transactional << AddIndex.new(table.name, index, concurrently: false)
        end
        later.each { |key| deferred << AddForeignKey.new(table.name, key, not_valid: false) }
      end
      plan.transactional.concat(deferred)
    end

    # Foreign key and check drops go to *constraint_drops*: the differ runs
    # them before every other statement, since a composite key depends on the
    # unique index of the table it references and a column drop cascades the
    # checks on it. An undeclared key SugarORM named is dropped even when its own column is,
    # as another table's column drop may wait on it.
    # ameba:disable Metrics/CyclomaticComplexity -- one branch per kind of column change
    private def self.alter(declared : Catalog::Table,
                           current : Catalog::Table,
                           plan : Plan,
                           dev_override : Bool,
                           constraint_drops : Array(Operation)) : Nil
      table = declared.name
      columns = current.columns.index_by(&.name)
      names = declared.columns.map(&.name).to_set
      renamed = {} of String => String
      dropped, claimed = Set(String).new, Set(String).new
      renames = [] of Operation
      changes = [] of Operation
      drops = [] of Operation
      key_adds = [] of Operation
      check_adds = [] of Operation

      declared.columns.each do |column|
        actual = columns[column.name]?
        source = column.renamed_from
        if source && !names.includes?(source) && !declared.drops.includes?(source) &&
           columns.has_key?(source)
          if actual
            plan.halts << rename_conflict(table, column.name, source)
            claimed << source
            next
          end
          renames << RenameColumn.new(table, source, column.name)
          renamed[source] = column.name
          actual = columns[source]
        end
        if actual
          compare(table, column, actual, plan, dev_override, changes)
        elsif column.nullable || column.default || column.identity
          changes << AddColumn.new(table, column)
        else
          halt(plan, dev_override, missing_default(table, column)) do
            changes << AddColumn.new(table, column)
          end
        end
      end

      current.columns.each do |column|
        next if names.includes?(column.name) || renamed.has_key?(column.name) ||
                claimed.includes?(column.name)
        if declared.drops.includes?(column.name)
          drops << DropColumn.new(table, column.name, explicit: true)
          dropped << column.name
        else
          halt(plan, dev_override, undeclared_column(table, column.name)) do
            drops << DropColumn.new(table, column.name, explicit: false)
            dropped << column.name
          end
        end
      end

      renamed_indexes = current.indexes.map do |index|
        index.copy_with(columns: index.columns.map { |column| renamed[column]? || column })
      end
      indexes = renamed_indexes.index_by(&.name)
      declared_names = declared.indexes.map(&.name).to_set
      swapped = Set(String).new
      declared.indexes.each do |index|
        found = indexes[index.name]?
        next if same_index?(found, index)
        if found
          # A live index under the swap name is reused only when it already has the
          # declared definition: CREATE … IF NOT EXISTS would skip any other.
          stale = indexes.reject { |name, live| same_index?(live, index.copy_with(name: name)) }
            .keys
          taken = declared_names | swapped | stale.to_set
          swap = index.copy_with(name: swap_name(index.name, taken))
          swapped << swap.name
          # A swap index a previous run built is kept; only the drop and rename remain.
          unless same_index?(indexes[swap.name]?, swap)
            plan.online << AddIndex.new(table, swap, concurrently: true)
          end
          plan.online << DropIndex.new(table, index.name)
          plan.online << RenameIndex.new(table, swap.name, index.name)
        else
          plan.online << AddIndex.new(table, index, concurrently: true)
        end
      end
      current.indexes.each do |index|
        next if declared.indexes.any? { |wanted| wanted.name == index.name }
        next if swapped.includes?(index.name)
        next if index.columns.any? { |column| dropped.includes?(column) }
        if owned_index?(table, index.name)
          plan.online << DropIndex.new(table, index.name)
        else
          plan.notes << "ignored index #{index.name} on #{table} (no schema declares it)"
        end
      end

      renamed_keys = current.foreign_keys.map do |key|
        key.copy_with(columns: key.columns.map { |column| renamed[column]? || column })
      end
      keys = renamed_keys.index_by(&.name)
      declared.foreign_keys.each do |key|
        found = keys[key.name]?
        next if found == key
        constraint_drops << DropForeignKey.new(table, key.name) if found
        key_adds << AddForeignKey.new(table, key, not_valid: true)
        plan.online << ValidateConstraint.new(table, key.name)
      end
      current.foreign_keys.each do |key|
        next if declared.foreign_keys.any? { |wanted| wanted.name == key.name }
        if owned_key?(table, key.name)
          constraint_drops << DropForeignKey.new(table, key.name)
        elsif key.columns.none? { |column| dropped.includes?(column) }
          plan.notes << "ignored foreign key #{key.name} on #{table} (no schema declares it)"
        end
      end

      compare_checks(declared, current, plan, constraint_drops, check_adds)

      steps = [renames, changes, drops, key_adds, check_adds]
      steps.each { |operations| plan.transactional.concat(operations) }
    end

    # Checks are added `NOT VALID` and validated online. An expression check is
    # compared by name only, since PostgreSQL rewrites its text. Only checks
    # named `check_…` are SugarORM's: an undeclared one is dropped and any other
    # is left in place with a note.
    private def self.compare_checks(declared : Catalog::Table,
                                    current : Catalog::Table,
                                    plan : Plan,
                                    constraint_drops : Array(Operation),
                                    check_adds : Array(Operation)) : Nil
      table = declared.name
      declared.checks.each do |check|
        found = current.checks.find { |live| live.name == check.name }
        next if found && (check.expression || found == check)
        constraint_drops << DropCheck.new(table, check.name) if found
        check_adds << AddCheck.new(table, check, not_valid: true)
        plan.online << ValidateConstraint.new(table, check.name)
      end
      current.checks.each do |live|
        next if declared.checks.any? { |wanted| wanted.name == live.name }
        if live.name.starts_with?("check_")
          constraint_drops << DropCheck.new(table, live.name)
        else
          plan.notes << "ignored check #{live.name} on #{table} (no schema declares it)"
        end
      end
    end

    # Whether *live*, as introspection read it, is *wanted*. A partial index's predicate is
    # compared through the digest its name carries, since PostgreSQL rewrites the text.
    private def self.same_index?(live : Catalog::Index?, wanted : Catalog::Index) : Bool
      return false unless live && live.where.nil? == wanted.where.nil?
      live.copy_with(where: wanted.where) == wanted
    end

    # The temporary name a changed index is built under, within 63 bytes: the
    # name with SWAP_SUFFIX, or with `_swap2`, `_swap3`… when that is the name
    # itself or one of the *taken* names. A partial index's `_where_<digest>` stays last,
    # so its swap index still reads as SugarORM's own partial index.
    def self.swap_name(name : String, taken : Set(String)) : String
      tail = name[/_where_\d+\z/]? || ""
      base = name[0, name.size - tail.size]
      attempt = 1
      loop do
        suffix = attempt == 1 ? SWAP_SUFFIX : "#{SWAP_SUFFIX}#{attempt}"
        candidate = "#{base[0, 63 - suffix.size - tail.size]}#{suffix}#{tail}"
        return candidate unless candidate == name || taken.includes?(candidate)
        attempt += 1
      end
    end

    # SugarORM names an index index_<table>_on_… and a key fk_<table>_…;
    # only those are its own to drop.
    private def self.owned_index?(table : String, name : String) : Bool
      name.starts_with?("index_#{table}_on_")
    end

    private def self.owned_key?(table : String, name : String) : Bool
      name.starts_with?("fk_#{table}_")
    end

    private def self.composite_self_reference?(table : Catalog::Table,
                                               key : Catalog::ForeignKey) : Bool
      key.references_table == table.name && key.columns.size > 1
    end

    # A key this plan adds must not wait on a unique index the plan only
    # builds afterwards, CONCURRENTLY: the key needs it to exist.
    private def self.halt_keys_awaiting_online_indexes(plan : Plan) : Nil
      online = online_unique_indexes(plan)
      return if online.empty?
      plan.transactional.each do |operation|
        case operation
        when CreateTable
          operation.table.foreign_keys.each do |key|
            awaiting_index(operation.table.name, key, online, plan)
          end
        when AddForeignKey
          awaiting_index(operation.table, operation.foreign_key, online, plan)
        end
      end
    end

    # The unique indexes *plan* builds online.
    private def self.online_unique_indexes(plan : Plan) : OnlineIndexes
      indexes = OnlineIndexes.new
      plan.online.each do |operation|
        next unless operation.is_a?(AddIndex) && operation.index.unique
        # A partial unique index backs no foreign key.
        next if operation.index.where
        indexes[{operation.table, operation.index.columns.sort}] = operation.index
      end
      indexes
    end

    private def self.awaiting_index(table : String,
                                    key : Catalog::ForeignKey,
                                    online : OnlineIndexes,
                                    plan : Plan) : Nil
      index = online[{key.references_table, key.references_columns.sort}]? || return
      plan.halts << online_index_awaited(table, key, index)
    end

    private def self.online_index_awaited(table : String,
                                          key : Catalog::ForeignKey,
                                          index : Catalog::Index) : Halt
      target = key.references_table
      columns = key.references_columns.join(", ")
      build = "CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS #{DDL.quote(index.name)} " \
              "ON #{DDL.quote(target)} (#{DDL.quote_list(index.columns)})"
      Halt.new(
        subject: "#{table}.#{key.name}",
        message: "#{key.name} references #{target} (#{columns}), whose unique " \
                 "index #{index.name} this diff would only build afterwards, CONCURRENTLY.",
        remediation: "build it first in a migration of its own: #{build}; " \
                     "migrate, then run frappe db diff again.",
        overridable: false,
      )
    end

    private def self.compare(table : String,
                             column : Catalog::Column,
                             actual : Catalog::Column,
                             plan : Plan,
                             dev_override : Bool,
                             changes : Array(Operation)) : Nil
      if column.primary != actual.primary || column.identity != actual.identity
        plan.halts << key_changed(table, column, actual)
        return
      end
      live_default = actual.default
      if column.sql_type != actual.sql_type
        live_default = change_type(table, column, actual, plan, dev_override, changes)
      end
      if column.nullable && !actual.nullable
        changes << AlterNull.new(table, column.name, nullable: true)
      elsif !column.nullable && actual.nullable
        halt(plan, dev_override, not_null_added(table, column)) do
          changes << AlterNull.new(table, column.name, nullable: false)
        end
      end
      return if column.identity || column.default == live_default
      changes << AlterDefault.new(table, column.name, column.default)
    end

    # A text column declared date is checked and retyped; every other type change
    # halts. Returns the default the live column has once the change has run.
    private def self.change_type(table : String,
                                 column : Catalog::Column,
                                 actual : Catalog::Column,
                                 plan : Plan,
                                 dev_override : Bool,
                                 changes : Array(Operation)) : String?
      if column.sql_type == DATE && actual.sql_type == TEXT
        retype_text_to_date(table, column, actual, plan, changes)
        return
      end
      halt(plan, dev_override, type_changed(table, column, actual)) do
        changes << AlterType.new(table, column.name, column.sql_type)
      end
      actual.default
    end

    # The check goes first, so a value that is not a day stops the migration before
    # anything changes. A default of the text column is dropped before its type changes.
    private def self.retype_text_to_date(table : String,
                                         column : Catalog::Column,
                                         actual : Catalog::Column,
                                         plan : Plan,
                                         changes : Array(Operation)) : Nil
      changes << AssertDateText.new(table, column.name)
      changes << AlterDefault.new(table, column.name, nil) if actual.default
      changes << AlterType.new(table, column.name, DATE, checked: true)
      plan.notes << "retyping #{table}.#{column.name} from text to date rewrites #{table} " \
                    "under an exclusive lock; its migration first checks every value"
    end

    private def self.halt(plan : Plan, dev_override : Bool, halt : Halt, &) : Nil
      if dev_override && halt.overridable
        plan.overridden << halt
        yield
      else
        plan.halts << halt
      end
    end

    private def self.invalid_index(index : String) : Halt
      Halt.new(
        subject: index,
        message: "index is INVALID, left behind by a failed CREATE INDEX CONCURRENTLY.",
        remediation: "run DROP INDEX CONCURRENTLY #{DDL.quote(index)}; then diff again.",
        overridable: false,
      )
    end

    private def self.rename_conflict(table : String,
                                     column : String,
                                     source : String) : Halt
      Halt.new(
        subject: "#{table}.#{column}",
        message: "both #{column} and its renamed_from source #{source} exist.",
        remediation: "remove renamed_from: :#{source} if the rename is finished, " \
                     "or record drop_column :#{source}.",
        overridable: false,
      )
    end

    private def self.missing_default(table : String, column : Catalog::Column) : Halt
      crystal = CRYSTAL_TYPES[column.sql_type]?
      remediation = if crystal
                      "give the field a default (field #{column.name} : #{crystal} = …) " \
                      "or make it nilable"
                    else
                      "declare the field nilable (a codec field takes no default), " \
                      "backfill existing rows, then make it required in a later change"
                    end
      Halt.new(
        subject: "#{table}.#{column.name}",
        message: "NOT NULL column without a default cannot be added to the existing " \
                 "#{table} table: existing rows have no value for it.",
        remediation: "#{remediation}; in development, --dev-override adds it as declared.",
      )
    end

    private def self.undeclared_column(table : String, column : String) : Halt
      Halt.new(
        subject: "#{table}.#{column}",
        message: "column exists in the database but no field declares it; " \
                 "SugarORM never drops a column it was not told to.",
        remediation: "declare the field again, " \
                     "mark its replacement renamed_from: :#{column}, " \
                     "or record the intent with drop_column :#{column}.",
      )
    end

    private def self.key_changed(table : String,
                                 column : Catalog::Column,
                                 actual : Catalog::Column) : Halt
      Halt.new(
        subject: "#{table}.#{column.name}",
        message: "primary key or identity differs from the database " \
                 "(declared primary: #{column.primary}, identity: #{column.identity}; " \
                 "database primary: #{actual.primary}, identity: #{actual.identity}).",
        remediation: "SugarORM does not rewrite primary keys; declare the key type the " \
                     "table has (`field id : Int64, primary: true`), or create a new table " \
                     "and copy the rows deliberately.",
        overridable: false,
      )
    end

    private def self.type_changed(table : String,
                                  column : Catalog::Column,
                                  actual : Catalog::Column) : Halt
      Halt.new(
        subject: "#{table}.#{column.name}",
        message: "declared type #{column.sql_type} differs from #{actual.sql_type} " \
                 "in the database; changing it rewrites #{table} " \
                 "under an exclusive lock.",
        remediation: "add a new field with the new type, backfill it, " \
                     "and drop_column :#{actual.name}; " \
                     "in development, --dev-override alters the type.",
      )
    end

    private def self.not_null_added(table : String, column : Catalog::Column) : Halt
      Halt.new(
        subject: "#{table}.#{column.name}",
        message: "SET NOT NULL scans #{table} under an exclusive lock " \
                 "and fails if any row holds NULL.",
        remediation: "keep the field nilable, or backfill it and add a " \
                     "CHECK (#{column.name} IS NOT NULL) NOT VALID constraint " \
                     "by hand first; in development, --dev-override sets NOT NULL.",
      )
    end
  end
end
