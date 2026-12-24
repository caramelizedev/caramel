require "./wording"

module SugarORM
  # The type-independent part of every changeset; `SugarORM::Invalid` holds one.
  abstract class AnyChangeset
    getter errors : Hash(String, Array(String)) = {} of String => Array(String)

    def valid? : Bool
      @errors.empty?
    end

    abstract def saved? : Bool

    # Adds an error under a column name or `"_base"`.
    def add_error(field : String, message : String) : Nil
      (@errors[field] ||= [] of String) << message
    end

    def error_messages : Array(String)
      @errors.flat_map do |field, messages|
        messages.map { |message| field == "_base" ? message : "#{field} #{message}" }
      end
    end
  end

  # Raised by the bang facade methods (`create!`, `update!`).
  class Invalid < Error
    getter changeset : AnyChangeset

    def initialize(@changeset : AnyChangeset)
      super("#{changeset.class} is invalid: #{changeset.error_messages.join("; ")}")
    end
  end

  # An explicit, validated mutation of schema `T`:
  #
  #     class Team::UpdateChangeset < SugarORM::Changeset(Team)
  #       param seats : Int32
  #
  #       def validate(cs)
  #         cs.validate_greater_than(:seats, 0)
  #       end
  #     end
  #
  # `Changeset.new(record, **changes)` builds an update and `Changeset.new(**changes)`
  # an insert; both accept exactly the declared params (checked at compile time).
  # Validations run on construction; `Repo.insert`/`Repo.update` persist.
  abstract class Changeset(T) < AnyChangeset
    @original : T? = nil
    @record : T? = nil
    @saved = false
    @changes = {} of String => Value
    # The column the violated index leads with, the column that takes the error and its message.
    @unique_constraints = [] of {String, String, String}
    # The constraint name, the column that takes the error and an explicit message.
    @check_constraints = [] of {String, String, String?}
    # Messages `foreign_key_constraint` words a belongs_to param's error with, by column.
    @reference_messages = {} of String => String
    # The version a form or client says it loaded, when the schema is versioned.
    @expected_version : Int64? = nil
    @stale = false

    # Declares a permitted param; it must name a non-system field of `T` with a
    # compatible type, or `id` when `T` is keyed by UUID.
    macro param(declaration)
      {% location = "\n  --> #{declaration.filename.id}:" +
                    "#{declaration.line_number}:#{declaration.column_number}" %}
      {% unless declaration.is_a?(TypeDeclaration) && declaration.value.is_a?(Nop) %}
        {% declaration.raise "param expects `param name : Type` (no default).\n" +
                             "Remediation: write it like `param seats : Int32`, " +
                             "naming a field of the schema." + location %}
      {% end %}
      {% schema = nil %}
      {% for ancestor in @type.ancestors %}
        {% if ancestor.name(generic_args: false).stringify == "SugarORM::Changeset" %}
          {% schema = ancestor.type_vars[0] %}
        {% end %}
      {% end %}
      {% fields = schema.constant(:SUGAR_FIELDS) %}
      {% unless fields %}
        {% declaration.raise "#{schema} has no `schema` block yet, " +
                             "so #{@type} cannot declare params.\n" +
                             "Remediation: define #{@type} after " +
                             "`schema \"table\" do ... end` in #{schema}." + location %}
      {% end %}
      {% name = declaration.var.id.stringify %}
      {% field = fields[name] %}
      {% unless field %}
        {% declaration.raise "param '#{name.id}' is not a field of #{schema}.\n" +
                             "Fields: #{fields.keys.join(", ").id}\n" +
                             "Remediation: rename the param to one of these fields, " +
                             "or add `field #{name.id} : Type` " +
                             "to #{schema}'s schema block." + location %}
      {% end %}
      {% if field[:system] && !(field[:primary] && field[:declared] == "UUID") %}
        {% if field[:primary] %}
          {% declaration.raise "param '#{name.id}' names #{schema}'s Int64 primary key, " +
                               "which the database assigns.\n" +
                               "Remediation: remove `param #{name.id}`, or key #{schema} " +
                               "by UUID so a changeset may supply it." + location %}
        {% end %}
        {% declaration.raise "param '#{name.id}' names #{schema}'s " +
                             "system-managed column '#{name.id}' " +
                             "(primary key, timestamp or tenant), " +
                             "which changesets never write.\n" +
                             "Remediation: remove `param #{name.id}`." + location %}
      {% end %}
      {% constant = "SUGAR_PARAM_#{name.upcase.id}".id %}
      {% if @type.has_constant?(constant) %}
        {% declaration.raise "param '#{name.id}' is declared twice in #{@type}.\n" +
                             "Remediation: remove the duplicate `param #{name.id}`." +
                             location %}
      {% end %}
      {% if field[:derived_from] %}
        {% declaration.raise "param '#{name.id}' names a field #{schema} derives from " +
                             "'#{field[:derived_from].id}', which every changeset fills.\n" +
                             "Remediation: declare `param #{field[:derived_from].id}` " +
                             "and remove `param #{name.id}`." + location %}
      {% end %}
      {% hint = field[:nullable] ? " (or its non-nil form)" : "" %}
      {% if field[:references] %}
        # A foreign key's type is its target's key type, which may be declared later, so
        # the param is checked once every type is known.
        {% accepted = declaration.type.stringify %}
        {% suffix = field[:nullable] ? "?" : "" %}
        {% head = "param '#{name.id} : #{declaration.type}' " +
                  "does not match #{schema} field '#{name.id} : " %}
        {% middle = "#{suffix.id}'.\nRemediation: declare `param #{name.id} : " %}
        {% tail = "#{suffix.id}`#{hint.id}." + location %}
        macro finished
          \{% column = parse_type({{ field[:type] }}).resolve %}
          \{% unless parse_type({{ accepted }}).resolve <= column %}
            \{% key = column.union_types.reject(&.nilable?)[0] %}
            \{% raise {{ head }} + "#{key}" + {{ middle }} + "#{key}" + {{ tail }} %}
          \{% end %}
        end
      {% else %}
        {% declared = declaration.type.resolve %}
        {% column = parse_type(field[:type]).resolve %}
        {% unless declared <= column %}
          {% declaration.raise "param '#{name.id} : #{declaration.type}' " +
                               "does not match #{schema} field '#{name.id} : #{column}'.\n" +
                               "Remediation: declare " +
                               "`param #{name.id} : #{field[:declared].id}`#{hint.id}." +
                               location %}
        {% end %}
        {% accepted = declared.union_types.map { |member| "::#{member}" }.join(" | ") %}
      {% end %}
      {% if field[:primary] %}
        private def __sugar_key_given? : Bool
          true
        end
      {% end %}
      # {name, accepted value type}
      {{ constant }} = { {{ name }}, {{ accepted }} }
    end

    # Makes this changeset's insert an upsert on a unique index `T` declares:
    # `upsert on: :tea_id, update: [:sold]`, or `on: [:a, :b]` for several columns. A
    # tenanted schema's index also holds the tenant column, which the insert stamps. The
    # `update:` fields the changeset writes are set from the new row (with `updated_at` and
    # the version column); with none, the existing row stays as it is. Either way `record`
    # is the stored row. The key and `update:` fields must be params of this changeset.
    macro upsert(*, on, update = nil)
      {% call = @caller.first %}
      {% location = "\n  --> #{call.filename.id}:#{call.line_number}:#{call.column_number}" %}
      {% schema = nil %}
      {% for ancestor in @type.ancestors %}
        {% if ancestor.name(generic_args: false).stringify == "SugarORM::Changeset" %}
          {% schema = ancestor.type_vars[0] %}
        {% end %}
      {% end %}
      {% fields = schema.constant(:SUGAR_FIELDS) %}
      {% unless fields %}
        {% on.raise "#{schema} has no `schema` block yet, " +
                    "so #{@type} cannot declare an upsert.\n" +
                    "Remediation: define #{@type} after " +
                    "`schema \"table\" do ... end` in #{schema}." + location %}
      {% end %}
      {% if @type.has_constant?(:SUGAR_UPSERT) %}
        {% on.raise "#{@type} declares upsert twice.\n" +
                    "Remediation: keep one `upsert`." + location %}
      {% end %}
      {% columns = nil %}
      {% if on.is_a?(SymbolLiteral) %}
        {% columns = [on.id.stringify] %}
      {% elsif on.is_a?(ArrayLiteral) && !on.empty? && on.all?(&.is_a?(SymbolLiteral)) %}
        {% columns = on.map(&.id.stringify) %}
      {% end %}
      {% unless columns %}
        {% on.raise "upsert expects `upsert on: :column`, or `upsert on: [:a, :b]` " +
                    "for a multi-column unique index, " +
                    "optionally with `update: [:field, …]`." + location %}
      {% end %}
      {% targets = schema.constant(:SUGAR_UNIQUE_INDEXES) %}
      {% key = columns.join("_and_") %}
      {% unless targets[key] %}
        {% names = targets.keys.join(", ") %}
        {% on.raise "#{schema} has no unique index on #{columns.join(", ").id}.\n" +
                    "Unique indexes: #{targets.empty? ? "none".id : names.id}\n" +
                    "Remediation: add `index :#{columns.join(", :").id}, unique: true` " +
                    "to #{schema}'s schema block, or name one of its unique indexes " +
                    "(a partial one, with `where:`, is no upsert target)." +
                    location %}
      {% end %}
      {% conflict = targets[key] %}
      {% updated = [] of Nil %}
      {% if update.is_a?(NilLiteral) %}
      {% elsif update.is_a?(ArrayLiteral) && update.all?(&.is_a?(SymbolLiteral)) %}
        {% for symbol in update %}
          {% field = symbol.id.stringify %}
          {% unless fields[field] %}
            {% on.raise "upsert updates '#{field.id}', which is not a field of #{schema}.\n" +
                        "Fields: #{fields.keys.join(", ").id}" + location %}
          {% end %}
          {% if conflict.includes?(field) %}
            {% on.raise "upsert cannot update '#{field.id}', " +
                        "which its conflict target matches.\n" +
                        "Remediation: remove :#{field.id} from update:." + location %}
          {% end %}
          {% if schema.has_constant?(:SUGAR_VERSION) && schema.constant(:SUGAR_VERSION) == field %}
            {% on.raise "upsert cannot update '#{field.id}', " +
                        "#{schema}'s version field; an upsert increments it.\n" +
                        "Remediation: remove :#{field.id} from update:." + location %}
          {% end %}
          {% updated << field %}
        {% end %}
      {% else %}
        {% on.raise "upsert's update: takes field symbols, like `update: [:sold]`." +
                    location %}
      {% end %}
      # {conflict columns, declared key columns, columns set on conflict, where it was declared}
      SUGAR_UPSERT = {
        conflict: [{% for column in conflict %}{{ column }}, {% end %}] of String,
        keys:     [{% for column in columns %}{{ column }}, {% end %}] of String,
        update:   [{% for column in updated %}{{ column }}, {% end %}] of String,
        at:       {{ location }},
      }
    end

    macro inherited
      # The typed constructors are generated once every `param` is known, so an
      # unknown keyword or a mistyped value fails at the caller's line.
      macro finished
        \{% names = @type.constants.select(&.starts_with?("SUGAR_PARAM_")) %}
        \{% params = names.map { |name| @type.constant(name) } %}
        \{% schema = nil %}
        \{% for ancestor in @type.ancestors %}
          \{% if ancestor.name(generic_args: false).stringify == "SugarORM::Changeset" %}
            \{% schema = ancestor.type_vars[0] %}
          \{% end %}
        \{% end %}
        \{% unset = " | ::Nil | ::SugarORM::Unset = ::SugarORM::UNSET" %}
        \{% declared = params.map { |param| "#{param[0].id} : #{param[1].id}" + unset } %}
        \{% keywords = declared.join(", ") %}
        \{% after_record = params.empty? ? "" : ", *, #{keywords.id}" %}
        \{% given = params.map { |param| param[0] } %}
        \{% derivations = [] of Nil %}
        \{% for field, column in schema.constant(:SUGAR_FIELDS) %}
          \{% source = column[:derived_from] %}
          \{% if source && given.includes?(source) %}
            \{% type = schema.constant(:SUGAR_FIELDS)[source][:type] %}
            \{% derivations << {field.stringify, source, type} %}
          \{% end %}
        \{% end %}

        def initialize(record : ::\{{schema}}\{{after_record.id}})
          @original = record
          \{% for param in params %}
            \{% name = param[0].id %}
            unless \{{name}}.is_a?(::SugarORM::Unset)
              __sugar_put(\{{param[0]}}, ::\{{schema}}.__sugar_encode_\{{name}}(\{{name}}))
            end
          \{% end %}
          \{% for derivation in derivations %}
            if (__sugar_source = \{{derivation[1].id}}).is_a?(\{{derivation[2].id}})
              __sugar_put(\{{derivation[0]}}, ::\{{schema}}.__sugar_encode_\{{derivation[0].id}}(
                ::\{{schema}}.__sugar_derive_\{{derivation[0].id}}(__sugar_source)))
            end
          \{% end %}
          __sugar_prepare
        end

        def initialize\{% unless params.empty? %}(*, \{{keywords.id}})\{% end %}
          \{% for param in params %}
            \{% name = param[0].id %}
            unless \{{name}}.is_a?(::SugarORM::Unset)
              __sugar_put(\{{param[0]}}, ::\{{schema}}.__sugar_encode_\{{name}}(\{{name}}))
            end
          \{% end %}
          \{% for derivation in derivations %}
            if (__sugar_source = \{{derivation[1].id}}).is_a?(\{{derivation[2].id}})
              __sugar_put(\{{derivation[0]}}, ::\{{schema}}.__sugar_encode_\{{derivation[0].id}}(
                ::\{{schema}}.__sugar_derive_\{{derivation[0].id}}(__sugar_source)))
            end
          \{% end %}
          __sugar_prepare
        end

        \{% if @type.has_constant?(:SUGAR_UPSERT) %}
          \{% upsert = @type.constant(:SUGAR_UPSERT) %}
          \{% fields = schema.constant(:SUGAR_FIELDS) %}
          \{% known = params.map { |param| param[0] } + derivations.map { |entry| entry[0] } %}
          \{% for column in upsert[:keys] + upsert[:update] %}
            \{% unless known.includes?(column) %}
              \{% raise "upsert names '#{column.id}', which is not a param of #{@type}.\n" +
                        "Remediation: add `param #{column.id} : " +
                        "#{fields[column][:declared].id}` to #{@type}." + upsert[:at] %}
            \{% end %}
          \{% end %}

          # :nodoc:
          def __sugar_upsert : NamedTuple(conflict: Array(String),
                                          keys: Array(String),
                                          update: Array(String))?
            {
              conflict: [\{% for c in upsert[:conflict] %}\{{ c }}, \{% end %}] of String,
              keys:     [\{% for c in upsert[:keys] %}\{{ c }}, \{% end %}] of String,
              update:   [
                \{% for c in upsert[:update] %}\{{ c }}, \{% end %}
                \{% for entry in derivations %}
                  \{% source_updated = upsert[:update].includes?(entry[1]) %}
                  \{% if source_updated && !upsert[:conflict].includes?(entry[0]) %}
                    \{{ entry[0] }},
                  \{% end %}
                \{% end %}
              ] of String,
            }
          end
        \{% end %}

        \{% fields = schema.constant(:SUGAR_FIELDS) %}
        \{% param_names = params.map { |param| param[0] } %}
        \{% references = param_names.select { |name| fields[name][:references] } %}
        \{% unless references.empty? %}
          # The belongs_to params of this changeset. A save that writes one of their keys
          # maps a violation of it to an error on the param, `Wording.reference_missing`.
          enum BelongsToParam
            \{% for name in references %}
              \{{ name.camelcase.id }}
            \{% end %}
          end

          # Words the error on *field* when the row its key names does not exist, deleted or
          # of another tenant, with *message* in place of `Wording.reference_missing`.
          def foreign_key_constraint(field : BelongsToParam, message : String) : Nil
            @reference_messages[\{{ references }}[field.value]] = message
          end

          private def __sugar_references : Array(String)
            \{{ references }}
          end
        \{% end %}
      end
    end

    # Override to validate; called once on construction with the changeset itself.
    def validate(cs) : Nil
    end

    def insert? : Bool
      @original.nil?
    end

    def saved? : Bool
      @saved
    end

    # True when an update found the record changed since it was loaded, or since the
    # version this changeset was given.
    def stale? : Bool
      @stale
    end

    # :nodoc:
    def __sugar_upsert : NamedTuple(conflict: Array(String),
      keys: Array(String),
      update: Array(String))?
      nil
    end

    # The fields this changeset writes; for an update only those that differ
    # from the record. An insert into a UUID-keyed schema lists its id.
    def changes : Hash(String, Value)
      @changes.dup
    end

    # The primary key this changeset writes or wrote: the record's for an update; for an
    # insert into a UUID-keyed schema, the id given to `param id` or minted when the
    # changeset was built.
    def id : T::PrimaryKey
      if stored = @record || @original
        return stored.__sugar_primary_value
      end
      {% if T.constant(:SUGAR_KEY) == "UUID" %}
        @changes[T.__sugar_primary_key].as(::UUID)
      {% else %}
        raise Error.new(
          "#{self.class} has not been inserted, and the database assigns #{T}'s Int64 id"
        )
      {% end %}
    end

    # The stored row after a save; for an update the original before it.
    def record : T
      @record || @original || raise Error.new(
        "#{self.class} has not been inserted, so it has no record yet"
      )
    end

    def add_error(field : T::Field, message : String) : Nil
      add_error(T.__sugar_column(field), message)
    end

    # Each field must be present: not nil and, for strings, not blank.
    def validate_required(*fields : T::Field, message : String = Wording.required) : Nil
      fields.each do |field|
        value = current(field)
        add_error(field, message) if value.nil? || (value.is_a?(String) && value.blank?)
      end
    end

    # A changed string must not be blank.
    def validate_presence(field : T::Field, message : String = Wording.blank) : Nil
      column = T.__sugar_column(field)
      return unless @changes.has_key?(column)
      value = @changes[column]
      add_error(column, message) if value.nil? || (value.is_a?(String) && value.blank?)
    end

    def validate_greater_than(field : T::Field,
                              than : Number,
                              message : String = Wording.greater_than(than)) : Nil
      number(field) { |value| add_error(field, message) unless value > than }
    end

    def validate_less_than(field : T::Field,
                           than : Number,
                           message : String = Wording.less_than(than)) : Nil
      number(field) { |value| add_error(field, message) unless value < than }
    end

    def validate_length(field : T::Field, min : Int32? = nil, max : Int32? = nil) : Nil
      string(field) do |value|
        if min && value.size < min
          add_error(field, Wording.too_short(min))
        elsif max && value.size > max
          add_error(field, Wording.too_long(max))
        end
      end
    end

    def validate_format(field : T::Field,
                        format : Regex,
                        message : String = Wording.invalid_format) : Nil
      string(field) { |value| add_error(field, message) unless format.matches?(value) }
    end

    def validate_inclusion(field : T::Field,
                           in values : Enumerable,
                           message : String = Wording.invalid) : Nil
      column = T.__sugar_column(field)
      return unless @changes.has_key?(column)
      value = @changes[column]
      listed = value.nil? || values.any? do |item|
        T.__sugar_encode_candidate(column, item) == value
      end
      add_error(field, message) unless listed
    end

    # Maps a unique violation (SQLSTATE 23505) of the index that leads with
    # `field` to an error on it, instead of raising, when this changeset saves. The error
    # goes on the field `on:` names, or, for a field derived from another, on that one.
    def unique_constraint(field : T::Field,
                          message : String = Wording.taken, *, on target : T::Field? = nil) : Nil
      column = T.__sugar_column(field)
      shown = target ? T.__sugar_column(target) : T.__sugar_error_column(column)
      @unique_constraints << {column, shown, message}
    end

    # Maps a violation (SQLSTATE 23514) of the range check `check`, named by its
    # column, to an error on that column, instead of raising, when this changeset
    # saves. Without a *message* the error says how far the value is out of range.
    def check_constraint(check : Symbol, message : String? = nil) : Nil
      declared = declared_check(check)
      column = declared.column
      unless column
        raise ArgumentError.new("check_constraint(:#{check}) names an expression check, " \
                                "which bounds no field; pass on: :field")
      end
      @check_constraints << {declared.name, T.__sugar_error_column(column), message}
    end

    # Maps a violation of any declared check, such as a named SQL expression, to
    # an error on *field*.
    def check_constraint(check : Symbol, *, on field : T::Field,
                         message : String = Wording.invalid) : Nil
      @check_constraints << {declared_check(check).name, T.__sugar_column(field), message}
    end

    # :nodoc:
    def __sugar_insert : Nil
      unless insert?
        raise ArgumentError.new(
          "#{self.class} was built from a record; use SugarORM::Repo.update"
        )
      end
      refuse_expected_version
      return if @saved || !valid?
      columns = @changes.keys
      values = @changes.values
      {% if T.has_constant?(:SUGAR_TENANT) %}
        columns << T.__sugar_tenant_column
        values << T.__sugar_tenant_stamp
      {% end %}
      upsert = __sugar_upsert
      sql = String.build do |io|
        io << "INSERT INTO " << T.__sugar_quoted_table
        if columns.empty?
          io << " DEFAULT VALUES"
        else
          io << " (" << columns.map { |column| %("#{column}") }.join(", ") << ") VALUES ("
          io << (1..columns.size).join(", ") { |index| "$#{index}" } << ")"
        end
        __sugar_write_conflict(io, upsert) if upsert
        io << " RETURNING " << T.__sugar_select_list
      end
      write do
        stored = Repo.query_one?(sql, values) { |rows| T.from_row(rows) }
        next stored if stored
        upsert ? existing_row(upsert[:conflict], columns, values) : nil
      end
    end

    # :nodoc:
    def __sugar_check_bulk : Nil
      unless insert?
        raise ArgumentError.new(
          "#{self.class} was built from a record; insert_all takes insert changesets"
        )
      end
      refuse_expected_version
      raise ArgumentError.new("#{self.class} was already inserted") if @saved
    end

    # :nodoc:
    def __sugar_saved(record : T) : Nil
      @record = record
      @saved = true
    end

    private def refuse_expected_version : Nil
      return unless @expected_version
      raise ArgumentError.new(
        "#{self.class} sets #{T.__sugar_version_column}, which only an update checks; " \
        "an insert starts at 0"
      )
    end

    # :nodoc:
    # Writes *changesets*, all of this class, as `Repo.insert_all` says.
    def self.__sugar_insert_all(changesets : Array(C)) : Bool forall C
      return true if changesets.empty?
      changesets.each(&.__sugar_check_bulk)
      return false unless changesets.all?(&.valid?)
      groups = {} of Array(String) => Array({C, Hash(String, Value)})
      changesets.each do |changeset|
        changes = changeset.changes
        (groups[changes.keys] ||= [] of {C, Hash(String, Value)}) << {changeset, changes}
      end
      if groups.has_key?([] of String)
        raise ArgumentError.new(
          "insert_all takes changesets that write at least one column; " \
          "insert #{self} with SugarORM::Repo.insert"
        )
      end
      upsert = changesets.first.__sugar_upsert
      if upsert
        groups.each_value { |group| refuse_duplicate_keys(group, upsert[:conflict]) }
      end
      Repo.transaction do
        groups.each_value { |group| insert_group(group, upsert) }
      end
      true
    end

    # The text a bulk insert sends for *value*: every column travels as an array of texts that
    # PostgreSQL casts to the column's type. A Time inside an array loses its fraction in
    # crystal-pg, so it is sent as text.
    private def self.bulk_text(value : Value) : String?
      case value
      when Nil   then nil
      when Time  then value.to_utc.to_rfc3339(fraction_digits: 6)
      when Array then raise ArgumentError.new("insert_all writes no array columns")
      else            value.to_s
      end
    end

    # What identifies a row by *conflict*: each column's text, the tenant's from the scope.
    private def self.change_key(conflict : Array(String),
                                changes : Hash(String, Value)) : Array(String?)
      conflict.map do |column|
        {% if T.has_constant?(:SUGAR_TENANT) %}
          next bulk_text(T.__sugar_tenant_stamp) if column == T.__sugar_tenant_column
        {% end %}
        bulk_text(changes[column]?)
      end
    end

    private def self.record_key(conflict : Array(String), record : T) : Array(String?)
      conflict.map { |column| bulk_text(record.__sugar_get(column)) }
    end

    private def self.refuse_duplicate_keys(group : Array({C, Hash(String, Value)}),
                                           conflict : Array(String)) : Nil forall C
      seen = Set(Array(String?)).new
      group.each do |(_, changes)|
        key = change_key(conflict, changes)
        next if seen.add?(key)
        raise ArgumentError.new(
          "insert_all got two changesets with the same #{conflict.join(", ")}: " \
          "#{key.join(", ")}; an upsert writes each key once"
        )
      end
    end

    # One INSERT of a group of changesets that write the same columns: each column is one
    # array, unnested into rows in the order of the group, so the SQL text is the same for any
    # number of rows.
    private def self.insert_group(group : Array({C, Hash(String, Value)}), upsert) : Nil forall C
      columns = group.first[1].keys
      binds = [] of Value
      arrays = [] of String
      columns.each do |column|
        binds << group.map { |(_, changes)| bulk_text(changes[column]) }
        arrays << "$#{binds.size}::#{T.__sugar_sql_type(column)}[]"
      end
      listed = columns.map { |column| %("#{column}") }
      selected = columns.map { |column| %(sugar_rows."#{column}") }
      {% if T.has_constant?(:SUGAR_TENANT) %}
        binds << T.__sugar_tenant_stamp
        listed << %("#{T.__sugar_tenant_column}")
        selected << "$#{binds.size}::#{T.__sugar_sql_type(T.__sugar_tenant_column)}"
      {% end %}
      sql = String.build do |io|
        io << "INSERT INTO " << T.__sugar_quoted_table << " (" << listed.join(", ") << ") "
        io << "SELECT " << selected.join(", ")
        io << " FROM unnest(" << arrays.join(", ") << ") WITH ORDINALITY AS sugar_rows("
        io << columns.map { |column| %("#{column}") }.join(", ") << ", sugar_position)"
        io << " ORDER BY sugar_position"
        group.first[0].__sugar_write_conflict(io, upsert) if upsert
        io << " RETURNING " << T.__sugar_select_list
      end
      records = Repo.query_all(sql, binds) { |rows| T.from_row(rows) }
      if upsert
        save_upserted(group, records, upsert[:conflict], upsert[:update], columns)
      else
        unless records.size == group.size
          raise Error.new(
            "insert_all wrote #{group.size} rows of #{T} but PostgreSQL returned #{records.size}"
          )
        end
        group.each_with_index { |(changeset, _), index| changeset.__sugar_saved(records[index]) }
      end
    end

    # Gives each changeset the row its key names. An upsert returns no row for a key that
    # DO NOTHING left alone, so those are read in one more statement.
    private def self.save_upserted(group : Array({C, Hash(String, Value)}),
                                   records : Array(T),
                                   conflict : Array(String),
                                   update : Array(String),
                                   columns : Array(String)) : Nil forall C
      found = {} of Array(String?) => T
      records.each { |record| found[record_key(conflict, record)] = record }
      left = [] of {C, Array(String?)}
      group.each do |(changeset, changes)|
        key = change_key(conflict, changes)
        if record = found[key]?
          changeset.__sugar_saved(record)
        else
          left << {changeset, key}
        end
      end
      return if left.empty?
      if update.none? { |column| columns.includes?(column) }
        read_existing(conflict, left.map { |(_, key)| key }).each do |record|
          found[record_key(conflict, record)] = record
        end
        left.reject! do |(changeset, key)|
          record = found[key]?
          changeset.__sugar_saved(record) if record
          !record.nil?
        end
      end
      return if left.empty?
      raise Error.new(
        "insert_all found no row of #{T} for #{conflict.join(", ")} #{left.first[1].join(", ")}"
      )
    end

    # The rows whose conflict columns hold *keys*, read in one statement.
    private def self.read_existing(conflict : Array(String),
                                   keys : Array(Array(String?))) : Array(T)
      binds = [] of Value
      arrays = [] of String
      conflict.each_with_index do |column, index|
        binds << keys.map { |key| key[index] }
        arrays << "$#{binds.size}::#{T.__sugar_sql_type(column)}[]"
      end
      names = conflict.map { |column| %("#{column}") }.join(", ")
      sql = "SELECT #{T.__sugar_select_list} FROM #{T.__sugar_quoted_table} " \
            "WHERE (#{names}) IN (SELECT * FROM unnest(#{arrays.join(", ")}))"
      Repo.query_all(sql, binds) { |rows| T.from_row(rows) }
    end

    # :nodoc:
    def __sugar_update : Nil
      original = @original || raise ArgumentError.new(
        "#{self.class} was built without a record; use SugarORM::Repo.insert"
      )
      return if @saved || !valid?
      version = loaded_version(original)
      expected = @expected_version
      if version && expected && expected != version[1]
        mark_stale
        return
      end
      if @changes.empty?
        write { stored_row(original, version) }
        return
      end
      assignments = @changes.keys.map_with_index do |column, index|
        %("#{column}" = $#{index + 1})
      end
      assignments << %("#{version[0]}" = "#{version[0]}" + 1) if version
      assignments << %("updated_at" = CURRENT_TIMESTAMP) if T.__sugar_timestamps?
      args = @changes.values
      args << original.__sugar_primary_value
      predicate = %("#{T.__sugar_primary_key}" = $#{args.size})
      if version
        args << version[1]
        predicate += %( AND "#{version[0]}" = $#{args.size})
      end
      sql = "UPDATE #{T.__sugar_quoted_table} SET #{assignments.join(", ")} " \
            "WHERE #{predicate}#{SugarORM.tenant_filter(T, args)} " \
            "RETURNING #{T.__sugar_select_list}"
      write { Repo.query_one?(sql, args) { |rows| T.from_row(rows) } }
    end

    # :nodoc:
    def __sugar_delete : Nil
      original = @original || raise ArgumentError.new(
        "#{self.class} was built without a record; there is nothing to delete"
      )
      if Repo.delete(original)
        @record = original
        @saved = true
      else
        add_error("_base", Wording.record_gone)
      end
    end

    private def __sugar_put(column : String, value) : Nil
      if column == T.__sugar_version_column
        @expected_version = value.as?(Int32 | Int64).try(&.to_i64)
        return
      end
      original = @original
      return if original && original.__sugar_get(column) == value
      @changes[column] = value
    end

    # Mints an insert's id, then NOT NULL checks (an insert must supply every column
    # without a default), then the user's `validate(cs)`. A given id may already be
    # taken; an update cannot change its record's id.
    private def __sugar_prepare : Nil
      key = T.__sugar_primary_key
      __sugar_mint_key if insert?
      add_error(key, Wording.key_kept) if !insert? && @changes.has_key?(key)
      T.__sugar_not_null_columns.each do |column|
        missing = if @changes.has_key?(column)
                    @changes[column].nil?
                  else
                    insert? && T.__sugar_required_columns.includes?(column)
                  end
        error_once(T.__sugar_error_column(column), Wording.required) if missing
      end
      require_upsert_keys
      validate(self)
      @unique_constraints << {key, key, Wording.taken} if insert? && __sugar_key_given?
    end

    # A UUID-keyed insert takes its id when it is built, unless `param id` gave one.
    private def __sugar_mint_key : Nil
      {% if T.constant(:SUGAR_KEY) == "UUID" %}
        key = T.__sugar_primary_key
        @changes[key] = ::SugarORM.uuid7 if @changes[key]?.nil?
      {% end %}
    end

    # Whether the changeset declares `param id`; that param's macro overrides it.
    private def __sugar_key_given? : Bool
      false
    end

    # An upsert's key is its conflict target, so an insert must supply every key column.
    private def require_upsert_keys : Nil
      upsert = __sugar_upsert
      return unless upsert && insert?
      upsert[:keys].each do |column|
        next if @changes.has_key?(column) && !@changes[column].nil?
        error_once(T.__sugar_error_column(column), Wording.required)
      end
    end

    # :nodoc:
    # The conflict clause of an upsert insert: update what `update:` names and the changeset
    # writes, or leave the existing row alone.
    def __sugar_write_conflict(io : IO, upsert) : Nil
      io << " ON CONFLICT (" << upsert[:conflict].map { |column| %("#{column}") }.join(", ")
      io << ")"
      updates = upsert[:update].select { |column| @changes.has_key?(column) }
      if updates.empty?
        io << " DO NOTHING"
        return
      end
      assignments = updates.map { |column| %("#{column}" = EXCLUDED."#{column}") }
      assignments << %("updated_at" = CURRENT_TIMESTAMP) if T.__sugar_timestamps?
      if version = T.__sugar_version_column
        assignments << %("#{version}" = #{T.__sugar_quoted_table}."#{version}" + 1)
      end
      io << " DO UPDATE SET " << assignments.join(", ")
    end

    # The row a DO NOTHING upsert met, read by the conflict columns (the tenant's included)
    # in a second statement: a CTE would share the INSERT's snapshot and miss a row that
    # committed meanwhile.
    private def existing_row(conflict : Array(String),
                             columns : Array(String),
                             values : Array(Value)) : T?
      args = conflict.map { |column| values[columns.index!(column)] }
      predicate = conflict.map_with_index { |column, index| %("#{column}" = $#{index + 1}) }
      sql = "SELECT #{T.__sugar_select_list} FROM #{T.__sugar_quoted_table} " \
            "WHERE #{predicate.join(" AND ")}"
      Repo.query_one?(sql, args) { |rows| T.from_row(rows) }
    end

    # The version column's name and the loaded record's version, for a versioned schema.
    private def loaded_version(original : T) : {String, Int64}?
      column = T.__sugar_version_column || return
      value = original.__sugar_get(column).as?(Int32 | Int64) || return
      {column, value.to_i64}
    end

    # The row a no-change update reads instead of writing: by primary key, the tenant's and, on
    # a versioned schema, at the loaded version, so a row gone or changed meanwhile answers as
    # it would to a changed update. `version` is `loaded_version`'s result, untyped because an
    # unversioned schema narrows it to `{NoReturn, Int64}?`.
    private def stored_row(original : T, version) : T?
      args = [original.__sugar_primary_value] of Value
      predicate = %("#{T.__sugar_primary_key}" = $1)
      if version
        args << version[1]
        predicate += %( AND "#{version[0]}" = $2)
      end
      sql = "SELECT #{T.__sugar_select_list} FROM #{T.__sugar_quoted_table} " \
            "WHERE #{predicate}#{SugarORM.tenant_filter(T, args)}"
      Repo.query_one?(sql, args) { |rows| T.from_row(rows) }
    end

    private def mark_stale : Nil
      @stale = true
      add_error("_base", Wording.record_stale)
    end

    # No row matched the write. On a versioned schema a row still visible to this changeset's
    # tenant means someone changed it; otherwise it is gone.
    private def missing_row : Nil
      if row_exists?
        mark_stale
      else
        add_error("_base", Wording.record_gone)
      end
    end

    private def row_exists? : Bool
      return false unless T.__sugar_version_column
      original = @original || return false
      args = [original.__sugar_primary_value] of Value
      sql = %(SELECT 1 FROM #{T.__sugar_quoted_table} WHERE "#{T.__sugar_primary_key}" = $1) +
            SugarORM.tenant_filter(T, args)
      !Repo.query_one?(sql, args, &.read(Int32)).nil?
    end

    # Runs the write (or a no-change update's read); inside a transaction a changeset that
    # maps a violation it may meet writes under a savepoint, so the mapped violation leaves
    # the transaction usable.
    # The block is captured so its query is compiled once, not once per path.
    private def write(&query : -> T?) : Nil
      stored = if maps_violations?
                 begin
                   Repo.in_transaction? ? Repo.transaction { query.call } : query.call
                 rescue ex : UniqueViolation | CheckViolation | ForeignKeyViolation
                   field, message = field_error(ex) || raise ex
                   return add_error(field, message)
                 end
               else
                 query.call
               end
      if stored
        @record = stored
        @saved = true
      else
        missing_row
      end
    end

    # Adds *message* to *field* unless it is there already, as when a derived field and the
    # field it derives from are both missing.
    private def error_once(field : String, message : String) : Nil
      add_error(field, message) unless @errors[field]?.try(&.includes?(message))
    end

    private def maps_violations? : Bool
      !(@unique_constraints.empty? && @check_constraints.empty? && written_references.empty?)
    end

    # The belongs_to params this save writes a key to; a save that leaves a key as it was
    # cannot break it.
    private def written_references : Array(String)
      __sugar_references.reject { |column| @changes[column]?.nil? }
    end

    # The belongs_to params of this changeset; generated with its params.
    private def __sugar_references : Array(String)
      [] of String
    end

    # The field and message a violation becomes, or nil when this changeset maps none: the
    # unique constraint whose column leads the violated index, the check the violation
    # names, or the belongs_to param this save writes whose key it names.
    private def field_error(violation : Error) : {String, String}?
      table = T.__sugar_table_name
      case violation
      when UniqueViolation
        entry = @unique_constraints.find { |(column, _, _)| violation.on?(table, column) }
        entry.try { |(_, shown, message)| {shown, message} }
      when CheckViolation
        return unless violation.table.nil? || violation.table == table
        entry = @check_constraints.find { |(name, _, _)| name == violation.constraint } || return
        {entry[1], entry[2] || range_message(entry[0])}
      when ForeignKeyViolation
        column = written_references.find { |name| violation.on?(table, name) } || return
        {column, @reference_messages[column]? || Wording.reference_missing}
      end
    end

    # The check `check` of `T`, or an ArgumentError listing the checks it declares.
    private def declared_check(check : Symbol) : Catalog::Check
      name = "check_#{T.__sugar_table_name}_#{check}"
      T.__sugar_checks.find { |declared| declared.name == name } || begin
        prefix = "check_#{T.__sugar_table_name}_"
        suffixes = T.__sugar_checks.map(&.name.lchop(prefix))
        raise ArgumentError.new(
          "#{T} declares no check named #{check}; its checks: #{suffixes.join(", ")}")
      end
    end

    # Says how the column's value breaks the range check named *name*.
    private def range_message(name : String) : String
      check = T.__sugar_checks.find! { |declared| declared.name == name }
      column = check.column || return Wording.invalid
      value = @changes.has_key?(column) ? @changes[column] : @original.try(&.__sugar_get(column))
      return Wording.invalid unless value.is_a?(Int32 | Int64)
      min, max = check.min, check.max
      if min && value < min
        Wording.at_least(min)
      elsif max && value > max
        Wording.at_most(max)
      else
        Wording.invalid
      end
    end

    private def current(field : T::Field) : Value
      column = T.__sugar_column(field)
      return @changes[column] if @changes.has_key?(column)
      @original.try(&.__sugar_get(column))
    end

    private def number(field : T::Field, & : Float64 | Int32 | Int64 ->) : Nil
      column = T.__sugar_column(field)
      return unless @changes.has_key?(column)
      case value = @changes[column]
      when Int32, Int64, Float64 then yield value
      when Nil
      else
        raise ArgumentError.new("#{self.class}: '#{column}' is not numeric, " \
                                "so it cannot take a numeric validation")
      end
    end

    private def string(field : T::Field, & : String ->) : Nil
      column = T.__sugar_column(field)
      return unless @changes.has_key?(column)
      case value = @changes[column]
      when String then yield value
      when Nil
      else
        raise ArgumentError.new("#{self.class}: '#{column}' is not a String, " \
                                "so it cannot take a string validation")
      end
    end
  end
end
