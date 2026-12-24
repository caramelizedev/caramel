module SugarORM
  # One WHERE predicate; `?` marks each bind and becomes `$n` when rendered.
  record Condition, sql : String, values : Array(Value), nullable : Bool = false do
    def self.column(column : String, value : Nil) : self
      new(%("#{column}" IS NULL), [] of Value)
    end

    def self.column(column : String, value : Array) : self
      new(%("#{column}" = ANY(?)), [value] of Value)
    end

    def self.column(column : String, value : Range) : self
      quoted = %("#{column}")
      first = value.begin
      last = value.end
      if first.nil? && last.nil?
        new("TRUE", [] of Value)
      elsif first.nil?
        new("#{quoted} #{value.excludes_end? ? "<" : "<="} ?", [last] of Value)
      elsif last.nil?
        new("#{quoted} >= ?", [first] of Value)
      elsif value.excludes_end?
        new("#{quoted} >= ? AND #{quoted} < ?", [first, last] of Value)
      else
        new("#{quoted} BETWEEN ? AND ?", [first, last] of Value)
      end
    end

    def self.column(column : String, value) : self
      new(%("#{column}" = ?), [value] of Value)
    end

    # The negation of `column(column, value)`. *nullable* says the column may hold NULL, so
    # the rows with no value stay in the result.
    def self.column_not(column : String, value : Nil, nullable : Bool) : self
      new(%("#{column}" IS NOT NULL), [] of Value)
    end

    def self.column_not(column : String, value : Array, nullable : Bool) : self
      column(column, value).copy_with(nullable: nullable).negate
    end

    def self.column_not(column : String, value : Range, nullable : Bool) : self
      column(column, value).copy_with(nullable: nullable).negate
    end

    def self.column_not(column : String, value, nullable : Bool) : self
      if nullable
        new(%("#{column}" IS DISTINCT FROM ?), [value] of Value, nullable: true)
      else
        new(%("#{column}" <> ?), [value] of Value)
      end
    end

    # A strict comparison: *operator* is ">" or "<".
    def self.compare(column : String, operator : String, value) : self
      unless operator == ">" || operator == "<"
        raise ArgumentError.new("compare takes > or <, not #{operator}")
      end
      new(%("#{column}" #{operator} ?), [value] of Value)
    end

    # LIKE over *text*, whose `\`, `%` and `_` match themselves. *at* is `:start`, `:end` or
    # `:within`.
    def self.text(column : String, text : String, at : Symbol, any_case : Bool,
                  nullable : Bool) : self
      escaped = text.gsub(/[\\%_]/) { |char| "\\#{char}" }
      pattern = case at
                when :start  then "#{escaped}%"
                when :end    then "%#{escaped}"
                when :within then "%#{escaped}%"
                else
                  raise ArgumentError.new("text takes :start, :end or :within, not #{at.inspect}")
                end
      new(%("#{column}" #{any_case ? "ILIKE" : "LIKE"} ?), [pattern] of Value, nullable: nullable)
    end

    # The rows this condition leaves out. A nullable condition may be NULL, and NOT NULL is
    # NULL, so it is compared with IS NOT TRUE to keep those rows.
    def negate : self
      if nullable
        self.class.new("(#{sql}) IS NOT TRUE", values, nullable)
      else
        self.class.new("NOT (#{sql})", values, nullable)
      end
    end
  end

  # What a keyword `where` returns for a value that may be nil. Each schema
  # generates `T::<Column>MayBeNil(Remediation)`, which has no query methods.
  abstract struct MayBeNil
  end

  # What a keyword `where` returns for `containing(document)` whose keys or value types the
  # field's JSON type does not have. Each schema generates
  # `T::<Column>DocumentMismatch(Remediation)`, which has no query methods.
  abstract struct DocumentMismatch
  end

  # A query some other query can restrict its rows by: `T` is the schema whose keys it yields.
  abstract struct Subquery(T)
    abstract def __sugar_in_condition(column : String) : ::SugarORM::Condition
    abstract def __sugar_exists_condition(key : String, owner : String,
                                          owner_key : String) : ::SugarORM::Condition
  end

  # ` AND "<tenant column>" = $n`, with the tenant appended to *args*, when
  # `T` is tenanted and scoped; "" otherwise.
  def self.tenant_filter(schema : T.class, args : Array(Value)) : String forall T
    {% if T.has_constant?(:SUGAR_TENANT) %}
      tenant = T.__sugar_tenant_scope || return ""
      args << tenant
      %( AND "#{T.__sugar_tenant_column}" = $#{args.size})
    {% else %}
      ""
    {% end %}
  end

  # One INNER JOIN a query holds: a derived table over a parent query, whose columns carry
  # the prefix `sugar_<name>__`. Its `?` binds are numbered with the query's.
  record Join, name : String, sql : String, values : Array(Value)

  record Clauses,
    conditions : Array(Condition) = [] of Condition,
    orders : Array(String) = [] of String,
    limit : Int32? = nil,
    offset : Int32? = nil,
    lock : String? = nil,
    joins : Array(Join) = [] of Join

  # Numbers the `?` of each fragment `$1`, `$2`, … in the order the fragments are written.
  class PlaceholderCounter
    # *taken* placeholders already stand before the first fragment.
    def initialize(taken : Int32 = 0)
      @count = taken
    end

    def number(sql : String) : String
      sql.gsub("?") { "$#{@count += 1}" }
    end
  end

  # One page of a keyset read, in the page's order. `after` is the cursor of the next page,
  # nil on the last; `before` is the cursor of the page before it, nil on the first. A
  # cursor is a primary key, or a field's value and a key, of type `K`.
  struct Page(R, K)
    include Enumerable(R)

    getter records : Array(R)
    getter after : K?
    getter before : K?

    def initialize(@records : Array(R), @after : K?, @before : K? = nil)
    end

    def each(& : R ->) : Nil
      @records.each { |record| yield record }
    end

    def size : Int32
      @records.size
    end

    def empty? : Bool
      @records.empty?
    end

    # Whether another page follows this one.
    def more? : Bool
      !@after.nil?
    end

    # Whether a page comes before this one.
    def earlier? : Bool
      !@before.nil?
    end

    # The query parameters of the next page: `{"after" => key}`, or for a page by a field
    # `{"after" => value, "after_key" => key}`; empty on the last page. A `Time` keeps the
    # microseconds PostgreSQL stores. A contract reads them with `cursor after : …`.
    def after_params(name : String = "after") : Hash(String, String)
      Page.params(name, @after)
    end

    # The query parameters of the page before this one, as `after_params` writes them.
    def before_params(name : String = "before") : Hash(String, String)
      Page.params(name, @before)
    end

    # :nodoc:
    def self.params(name : String, cursor : Nil) : Hash(String, String)
      {} of String => String
    end

    # :nodoc:
    def self.params(name : String, cursor : Tuple(V, W)) : Hash(String, String) forall V, W
      {name => param(cursor[0]), "#{name}_key" => param(cursor[1])}
    end

    # :nodoc:
    def self.params(name : String, cursor) : Hash(String, String)
      {name => param(cursor)}
    end

    private def self.param(value : Time) : String
      value.to_rfc3339(fraction_digits: 6)
    end

    private def self.param(value) : String
      value.to_s
    end
  end

  # An immutable query over schema `T`; `P` is the NamedTuple of preload
  # loaders. Every clause returns a new query. Each schema generates
  # `T::QueryOf(P)` with its typed `where` and `preload` overloads.
  abstract struct Query(T, P) < Subquery(T)
    # Fully qualified: the generated `T::QueryOf` expands these defaults in its
    # own scope.
    def initialize(@clauses : ::SugarORM::Clauses = ::SugarORM::Clauses.new,
                   @preloads : P = NamedTuple.new)
    end

    # A raw predicate with `?` binds: `where("seats > ?", 3)`.
    def where(fragment : String, *args) : self
      placeholders = fragment.count('?')
      unless placeholders == args.size
        message = "where(#{fragment.inspect}) has #{placeholders} '?' placeholders " \
                  "but #{args.size} values"
        raise ArgumentError.new(message)
      end
      values = [] of Value
      args.each { |arg| values << arg }
      __sugar_where([::SugarORM::Condition.new("(#{fragment})", values)])
    end

    # A predicate built as a `Condition`, such as one a library builds from a rule. Its `?`
    # binds take its values in order, and it is parenthesized, as a fragment is, so an
    # `OR` inside it cannot reach the conditions beside it. It is not an overload of
    # `where`, which would turn "no parameter named" into "no overload matches".
    def where_condition(condition : ::SugarORM::Condition) : self
      __sugar_where([::SugarORM::Condition.new("(#{condition.sql})", condition.values)])
    end

    # `field` is checked at compile time through the generated `T::Field` enum.
    # `direction` stays a Symbol so an unknown field is reported on the field:
    # Crystal misattributes the failure when two symbol arguments autocast.
    def order_by(field : T::Field, direction : Symbol = :asc) : self
      sql = direction_sql(direction)
      order = %("#{T.__sugar_column(field)}" #{sql})
      self.class.new(@clauses.copy_with(orders: @clauses.orders + [order]), @preloads)
    end

    def limit(count : Int32) : self
      raise ArgumentError.new("limit must not be negative") if count < 0
      self.class.new(@clauses.copy_with(limit: count), @preloads)
    end

    def offset(count : Int32) : self
      raise ArgumentError.new("offset must not be negative") if count < 0
      self.class.new(@clauses.copy_with(offset: count), @preloads)
    end

    # Locks the rows this query returns until the transaction ends. *strength* is `:update`
    # (`FOR UPDATE`), `:no_key_update`, which lets another transaction insert a row that
    # references a locked one, `:share` or `:key_share`. *wait* is `:wait`, `:nowait`, which
    # raises `SugarORM::LockNotAvailable` at a row another transaction holds, or
    # `:skip_locked`, which leaves that row out, so workers that claim jobs each get another.
    # Order the query (`order_by(:id)`) so competing transactions lock several rows in one
    # order; a lock does not replace a permission check. Preloaded associations are not locked.
    def lock(strength : Symbol = :update, *, wait : Symbol = :wait) : self
      self.class.new(@clauses.copy_with(lock: lock_sql(strength, wait)), @preloads)
    end

    protected def __sugar_where(conditions : Array(::SugarORM::Condition)) : self
      clauses = @clauses.copy_with(conditions: @clauses.conditions + conditions)
      self.class.new(clauses, @preloads)
    end

    # The rows this query leaves out: its conditions, as one, are replaced by their
    # complement, so the rows it matches and the rows its `rest` matches are every row.
    # `IS NOT TRUE` keeps the rows where a condition is NULL, which `NOT` would leave out of
    # both halves. Orders, preloads and a lock stay. A tenant's condition is added when the
    # query runs, so it stays outside the complement.
    def rest : self
      raise ArgumentError.new("rest takes a query without joins") unless @clauses.joins.empty?
      unless @clauses.limit.nil? && @clauses.offset.nil?
        raise ArgumentError.new("rest takes a query without limit or offset")
      end
      conditions = @clauses.conditions
      complement = if conditions.empty?
                     ::SugarORM::Condition.new("FALSE", [] of ::SugarORM::Value)
                   else
                     ::SugarORM::Condition.new(
                       "(#{conditions.map(&.sql).join(" AND ")}) IS NOT TRUE",
                       conditions.flat_map(&.values))
                   end
      self.class.new(@clauses.copy_with(conditions: [complement]), @preloads)
    end

    # The rows this query matches, and the rows *other* matches: their conditions, each joined
    # by AND, become one `(…) OR (…)`, written where both name the same schema's columns.
    # This query's orders, joins, preloads and lock stay; *other* brings only its conditions,
    # so it may not order, limit, join, lock or preload. A tenant's condition is added when
    # the query runs, outside the OR, so neither half can reach another tenant's rows.
    def or(other : ::SugarORM::Query(T, NamedTuple())) : self
      mine = @clauses
      theirs = other.@clauses
      refuse_or_without_conditions(mine, "or takes a query with conditions")
      refuse_or_without_conditions(theirs, "or takes a query with conditions to add")
      unless mine.limit.nil? && mine.offset.nil?
        raise ArgumentError.new("or takes a query without limit or offset")
      end
      if theirs.lock || !(theirs.orders.empty? && theirs.joins.empty?) ||
         !(theirs.limit.nil? && theirs.offset.nil?)
        raise ArgumentError.new(
          "or adds only the other query's conditions; " \
          "order, limit, join and lock the query or is called on"
        )
      end
      either = ::SugarORM::Condition.new(
        "(#{or_half(mine)} OR #{or_half(theirs)})",
        mine.conditions.flat_map(&.values) + theirs.conditions.flat_map(&.values),
        (mine.conditions + theirs.conditions).any?(&.nullable))
      self.class.new(@clauses.copy_with(conditions: [either]), @preloads)
    end

    private def refuse_or_without_conditions(clauses : ::SugarORM::Clauses, message : String)
      raise ArgumentError.new(message) if clauses.conditions.empty?
    end

    # One side of an OR, parenthesised whole and per condition, as a condition's SQL may hold
    # an OR of its own.
    private def or_half(clauses : ::SugarORM::Clauses) : String
      "(#{clauses.conditions.map { |condition| "(#{condition.sql})" }.join(" AND ")})"
    end

    # The SELECT this query runs (before preloads), for inspection.
    def to_sql : String
      String.build do |io|
        io << "SELECT " << T.__sugar_select_list << " FROM "
        write_source(io, order: true)
        @clauses.lock.try { |lock| io << ' ' << lock }
      end
    end

    # The bind values for `to_sql`, in `$n` order: the joins' first, then the conditions'.
    def binds : Array(::SugarORM::Value)
      @clauses.joins.flat_map(&.values) + conditions.flat_map(&.values)
    end

    # All matching records: `Array(T)`, or `Array(Loaded(T, L))` once preloaded.
    # Each preloaded association costs exactly one extra query.
    def to_a
      __sugar_with_preloads(__sugar_rows)
    end

    # The rows this query reads, without its preloads; public for `page` only, which reads one
    # row more than it returns and preloads only the rows it keeps.
    def __sugar_rows : Array(T)
      refuse_lock_with_joins
      refuse_lock_outside_transaction
      ::SugarORM::Repo.query_all(to_sql, binds) { |rows| T.from_row(rows) }
    end

    # *records* with this query's preloads loaded, or *records* itself when it has none.
    private def __sugar_with_preloads(records : Array(T))
      {% if P.keys.empty? %}
        records
      {% else %}
        {% for key in P.keys %}
          %loaded{key} = @preloads[{{ key.symbolize }}].load(records)
        {% end %}
        records.map_with_index do |record, index|
          ::SugarORM::Loaded.new(record, {
            {% for key in P.keys %}
              {{ key }}: %loaded{key}[index],
            {% end %}
          })
        end
      {% end %}
    end

    def each(&) : Nil
      to_a.each { |record| yield record }
    end

    # The first record by the query's order (primary key when unordered), or nil.
    def first
      query = @clauses.orders.empty? ? order_by_primary_key : self
      query.limit(1).to_a.first?
    end

    def first!
      first || raise ::SugarORM::NotFound.new("No #{T} matched: #{to_sql}")
    end

    def find(id : T::PrimaryKey)
      condition = ::SugarORM::Condition.column(T.__sugar_primary_key, id)
      __sugar_where([condition]).limit(1).to_a.first?
    end

    def find!(id : T::PrimaryKey)
      find(id) || raise ::SugarORM::NotFound.new(
        "#{T} with #{T.__sugar_primary_key} = #{id} was not found"
      )
    end

    def count : Int64
      refuse_lock("count")
      sql = if @clauses.limit || @clauses.offset
              "SELECT count(*) FROM (SELECT 1 FROM #{source}) AS sugar_count"
            else
              "SELECT count(*) FROM #{source(order: false)}"
            end
      ::SugarORM::Repo.query_one?(sql, binds, &.read(Int64)) || 0_i64
    end

    def exists? : Bool
      refuse_lock("exists?")
      sql = "SELECT EXISTS (SELECT 1 FROM #{source})"
      ::SugarORM::Repo.query_one?(sql, binds, &.read(Bool)) || false
    end

    # The sum of *field* over the matching rows as PostgreSQL's exact text: "0" when no
    # row matches or every value is NULL. Text keeps an integer, bigint, numeric or double
    # precision sum exact without a Crystal type per column; the caller builds its type.
    def sum_text(field : T::Field) : String
      refuse_lock("sum_text")
      column = %("#{T.__sugar_column(field)}")
      sql = if @clauses.limit || @clauses.offset
              inner = "SELECT #{column} FROM #{source}"
              "SELECT coalesce(sum(#{column}), 0)::text FROM (#{inner}) AS sugar_sum"
            else
              "SELECT coalesce(sum(#{column}), 0)::text FROM #{source(order: false)}"
            end
      ::SugarORM::Repo.query_one?(sql, binds, &.read(String)) || "0"
    end

    {% for name in %w[min max avg] %}
      # The {{ name.id }} of *field* over the matching rows as PostgreSQL's exact text, or nil
      # when no row matches or every value is NULL. Like `sum_text`, the caller builds its type.
      def {{ name.id }}_text(field : T::Field) : String?
        refuse_lock({{ "#{name.id}_text" }})
        column = %("#{T.__sugar_column(field)}")
        sql = if @clauses.limit || @clauses.offset
                inner = "SELECT #{column} FROM #{source}"
                "SELECT {{ name.id }}(#{column})::text FROM (#{inner}) AS sugar_{{ name.id }}"
              else
                "SELECT {{ name.id }}(#{column})::text FROM #{source(order: false)}"
              end
        ::SugarORM::Repo.query_one?(sql, binds, &.read(String?))
      end
    {% end %}

    # Each value of *by* among the matching rows, as text (nil for NULL), with the sum of
    # *of* over its rows as exact text, ordered by *by* (NULL last).
    def group_sum_text(by : T::Field, of : T::Field) : Array({String?, String})
      refuse_lock("group_sum_text")
      unless @clauses.orders.empty?
        raise ArgumentError.new(
          "group_sum_text orders by its key; remove order_by from this query"
        )
      end
      if @clauses.limit || @clauses.offset
        raise ArgumentError.new(
          "group_sum_text groups every matching row; remove limit and offset from this query"
        )
      end
      key = %("#{T.__sugar_column(by)}")
      column = %("#{T.__sugar_column(of)}")
      sql = "SELECT #{key}::text, coalesce(sum(#{column}), 0)::text " \
            "FROM #{source(order: false)} GROUP BY #{key} ORDER BY #{key}"
      ::SugarORM::Repo.query_all(sql, binds) { |rows| {rows.read(String?), rows.read(String)} }
    end

    # Each value of *by* among the matching rows, as text (nil for NULL), with how many rows
    # hold it, ordered by *by* (NULL last).
    def group_count(by : T::Field) : Array({String?, Int64})
      refuse_lock("group_count")
      unless @clauses.orders.empty?
        raise ArgumentError.new(
          "group_count orders by its key; remove order_by from this query"
        )
      end
      if @clauses.limit || @clauses.offset
        raise ArgumentError.new(
          "group_count groups every matching row; remove limit and offset from this query"
        )
      end
      key = %("#{T.__sugar_column(by)}")
      sql = "SELECT #{key}::text, count(*) FROM #{source(order: false)} " \
            "GROUP BY #{key} ORDER BY #{key}"
      ::SugarORM::Repo.query_all(sql, binds) { |rows| {rows.read(String?), rows.read(Int64)} }
    end

    # Reads every matching row in batches of *size*, in primary-key order, one statement per
    # batch, and yields each batch as `to_a` returns its rows. A short batch is the last.
    # The query sets its own order and limit, so it takes neither.
    def each_batch(size : Int32 = 1000, &)
      refuse_keyset("each_batch", size)
      raise ArgumentError.new(
        "each_batch reads in several statements; remove .lock from this query"
      ) if @clauses.lock
      cursor = nil.as(T::PrimaryKey?)
      loop do
        records = keyset(cursor, :asc, size).to_a
        break if records.empty?
        yield records
        break if records.size < size
        cursor = records.last.__sugar_primary_value
      end
    end

    # One page of *size* rows in primary-key order, ascending or `direction: :desc`: the rows
    # after the row *after* names, or the rows just before the row *before* names, each the
    # cursor a page returned. `after` of the result is the cursor of the next page, nil on the
    # last, and `before` the cursor of the page before it, nil on the first.
    def page(size : Int32,
             after : T::PrimaryKey? = nil,
             direction : Symbol = :asc,
             *,
             before : T::PrimaryKey? = nil)
      after_key = after.try { |key| [key] of Value }
      before_key = before.try { |key| [key] of Value }
      __sugar_page([] of String, after_key, before_key, direction, size, &.__sugar_primary_value)
    end

    # One page in the order of *columns*, then the primary key, past the cursor *after* or just
    # before the cursor *before* (the stored values of *columns* and the key), with its
    # preloads; the block makes a row's cursor. Public for the generated `page(by:)` only.
    def __sugar_page(columns : Array(String),
                     after : Array(Value)?,
                     before : Array(Value)?,
                     direction : Symbol,
                     size : Int32,
                     & : T -> K) forall K
      refuse_page(columns, size, direction, after && before)
      backward = !before.nil?
      reading = backward ? (direction == :asc ? :desc : :asc) : direction
      rows = keyset_rows(columns, before || after, reading, size + 1)
      kept = rows.first(size)
      kept.reverse! if backward
      more = rows.size > size
      last = kept.last? if backward || more
      first = kept.first? if (backward && more) || (!backward && after)
      records = __sugar_with_preloads(kept)
      next_cursor = last.try { |row| yield row }
      previous_cursor = first.try { |row| yield row }
      ::SugarORM::Page(typeof(records.first), K).new(records, next_cursor, previous_cursor)
    end

    # The condition keyword `where` adds for a belongs_to parent query; public for that call only.
    def __sugar_in_condition(column : String) : ::SugarORM::Condition
      refuse_lock("a parent query in where")
      unless @clauses.joins.empty?
        raise ArgumentError.new("where takes a parent query without joins")
      end
      predicates = conditions
      sql = String.build do |io|
        io << "\"#{column}\" IN (SELECT \"#{T.__sugar_primary_key}\" FROM "
        write_source(io, order: true, numbered: false)
        io << ")"
      end
      ::SugarORM::Condition.new(sql, predicates.flat_map(&.values))
    end

    # The conditions and orders a preload of `T` rows adds to its own statement; public for
    # that call only. A limit or an offset would apply to every owner's rows together.
    def __sugar_preload_scope : ::SugarORM::PreloadScope
      refuse_lock("a preload's query")
      unless @clauses.joins.empty? && @clauses.limit.nil? && @clauses.offset.nil?
        raise ArgumentError.new(
          "preload takes a query without joins, limit or offset; " \
          "a limit would count every owner's rows together"
        )
      end
      ::SugarORM::PreloadScope.new(@clauses.conditions, @clauses.orders)
    end

    # The condition keyword `where` adds for a has_many or has_one child query; public for that
    # call only. The child's own conditions and tenant go inside the EXISTS, which names the
    # child's table, so a child query that itself narrows by its children nests to any depth.
    # A child of the owner's own schema takes an alias no nested condition uses, so *owner*
    # still names the outer row, and its nested conditions name the alias for its rows.
    def __sugar_exists_condition(key : String, owner : String,
                                 owner_key : String) : ::SugarORM::Condition
      refuse_lock("a child query in where")
      unless @clauses.joins.empty? && @clauses.limit.nil? && @clauses.offset.nil?
        raise ArgumentError.new("where takes a child query without joins, limit or offset")
      end
      raise ArgumentError.new("where takes a child query without preloads") unless @preloads.empty?
      predicates = conditions
      table = child = T.__sugar_quoted_table
      if table == owner
        child = child_alias(predicates)
        predicates = predicates.map do |predicate|
          predicate.copy_with(sql: predicate.sql.gsub("#{table}.", "#{child}."))
        end
        table = "#{table} AS #{child}"
      end
      link = %(#{child}."#{key}" = #{owner}."#{owner_key}")
      filters = ([link] + predicates.map(&.sql)).join(" AND ")
      ::SugarORM::Condition.new("EXISTS (SELECT 1 FROM #{table} WHERE #{filters})",
        predicates.flat_map(&.values))
    end

    # `"sugar_child"`, or `"sugar_child_<n>"` when a nested condition already uses that.
    private def child_alias(predicates : Array(::SugarORM::Condition)) : String
      name = %("sugar_child")
      count = 0
      while predicates.any?(&.sql.includes?(name))
        count += 1
        name = %("sugar_child_#{count}")
      end
      name
    end

    # The join `joins` adds to a query over another schema; public for that call only. The
    # parent's rows become a derived table whose columns are prefixed `sugar_<name>__`, so
    # the base query's unqualified columns stay unambiguous.
    def __sugar_join_condition(name : String, owner : String, column : String) : ::SugarORM::Join
      refuse_lock("joins")
      unless @clauses.joins.empty?
        raise ArgumentError.new("joins takes a parent query without joins")
      end
      table = "sugar_#{name}"
      selected = T.__sugar_column_names.map do |each|
        %("#{each}" AS "#{table}__#{each}")
      end
      key = %("#{table}"."#{table}__#{T.__sugar_primary_key}")
      sql = String.build do |io|
        io << "INNER JOIN (SELECT " << selected.join(", ") << " FROM "
        write_source(io, order: true, numbered: false)
        io << ") AS \"" << table << "\" ON " << key << " = " << owner << %(."#{column}")
      end
      ::SugarORM::Join.new(name, sql, conditions.flat_map(&.values))
    end

    # Adds the INNER JOIN of the association *name*, keeping the rows whose *column* holds
    # the key of a row *parent* matches. Each association is joined once.
    protected def __sugar_join(name : String,
                               column : String,
                               parent : ::SugarORM::Query(U, Q)) : self forall U, Q
      if @clauses.joins.any? { |join| join.name == name }
        raise ArgumentError.new("joins(:#{name}) is given twice; pass one parent query")
      end
      join = parent.__sugar_join_condition(name, T.__sugar_quoted_table, column)
      self.class.new(@clauses.copy_with(joins: @clauses.joins + [join]), @preloads)
    end

    # Orders by *column* of the association *name*, which `joins` must have joined first.
    protected def __sugar_order_by_joined(name : String, column : String, direction : Symbol) : self
      unless @clauses.joins.any? { |join| join.name == name }
        raise ArgumentError.new("order_by_joined(:#{name}, …) needs joins(:#{name}) first")
      end
      order = %("sugar_#{name}__#{column}" #{direction_sql(direction)})
      self.class.new(@clauses.copy_with(orders: @clauses.orders + [order]), @preloads)
    end

    # Deletes every matching row and returns how many were deleted.
    def delete_all : Int64
      refuse_lock("delete_all")
      unless @clauses.joins.empty?
        raise ArgumentError.new(
          "delete_all deletes from one table; narrow by a parent query, " \
          "where(<belongs_to>: parent), instead of joins"
        )
      end
      table = T.__sugar_quoted_table
      sql = if @clauses.limit || @clauses.offset
              primary_key = %("#{T.__sugar_primary_key}")
              matching = "SELECT #{primary_key} FROM #{source}"
              "DELETE FROM #{table} WHERE #{primary_key} IN (#{matching})"
            else
              "DELETE FROM #{source(order: false)}"
            end
      ::SugarORM::Repo.exec(sql, binds).rows_affected
    end

    # The UPDATE behind each schema's generated `update_all`: *changes* maps a column to its
    # encoded value. Each schema checks the names and types at compile time.
    protected def __sugar_update_all(changes : Hash(String, ::SugarORM::Value)) : Int64
      refuse_lock("update_all")
      raise ArgumentError.new("update_all takes at least one field to set") if changes.empty?
      unless @clauses.joins.empty?
        raise ArgumentError.new(
          "update_all updates one table; narrow by a parent query, " \
          "where(<belongs_to>: parent), instead of joins"
        )
      end
      unless @clauses.limit.nil? && @clauses.offset.nil?
        raise ArgumentError.new("update_all updates every matching row; remove limit and offset")
      end
      unless @clauses.orders.empty?
        raise ArgumentError.new("update_all updates rows in no order; remove order_by")
      end
      # The SET values take the first placeholders, and the filters' binds follow them.
      args = changes.values
      assignments = changes.keys.map_with_index { |column, index| %("#{column}" = $#{index + 1}) }
      numbers = ::SugarORM::PlaceholderCounter.new(args.size)
      filters = String.build do |io|
        write_filters(io, order: false, numbered: true, numbers: numbers)
      end
      args.concat(binds)
      if version = T.__sugar_version_column
        assignments << %("#{version}" = "#{version}" + 1)
      end
      assignments << %("updated_at" = CURRENT_TIMESTAMP) if T.__sugar_timestamps?
      sql = "UPDATE #{T.__sugar_quoted_table} SET #{assignments.join(", ")}#{filters}"
      ::SugarORM::Repo.exec(sql, args).rows_affected
    end

    def to_a(db : ::SugarORM::Handle)
      ::SugarORM::Repo.using(db) { to_a }
    end

    def each(db : ::SugarORM::Handle, &) : Nil
      ::SugarORM::Repo.using(db) { each { |record| yield record } }
    end

    {% for name in %w[first first! count exists? delete_all] %}
      def {{ name.id }}(db : ::SugarORM::Handle)
        ::SugarORM::Repo.using(db) { {{ name.id }} }
      end
    {% end %}

    def find(db : ::SugarORM::Handle, id : T::PrimaryKey)
      ::SugarORM::Repo.using(db) { find(id) }
    end

    def find!(db : ::SugarORM::Handle, id : T::PrimaryKey)
      ::SugarORM::Repo.using(db) { find!(id) }
    end

    def sum_text(db : ::SugarORM::Handle, field : T::Field) : String
      ::SugarORM::Repo.using(db) { sum_text(field) }
    end

    def group_sum_text(db : ::SugarORM::Handle, by : T::Field, of : T::Field)
      ::SugarORM::Repo.using(db) { group_sum_text(by, of) }
    end

    {% for name in %w[min_text max_text avg_text group_count] %}
      def {{ name.id }}(db : ::SugarORM::Handle, field : T::Field)
        ::SugarORM::Repo.using(db) { {{ name.id }}(field) }
      end
    {% end %}

    def each_batch(db : ::SugarORM::Handle, size : Int32 = 1000, &)
      ::SugarORM::Repo.using(db) { each_batch(size) { |batch| yield batch } }
    end

    def page(db : ::SugarORM::Handle,
             size : Int32,
             after : T::PrimaryKey? = nil,
             direction : Symbol = :asc,
             *,
             before : T::PrimaryKey? = nil)
      ::SugarORM::Repo.using(db) { page(size, after, direction, before: before) }
    end

    # `Team::Query.where(...)` and friends start from an empty query.
    def self.where(fragment : String, *args)
      new.where(fragment, *args)
    end

    def self.order_by(field : T::Field, direction : Symbol = :asc)
      new.order_by(field, direction)
    end

    def self.sum_text(field : T::Field)
      new.sum_text(field)
    end

    def self.group_sum_text(by : T::Field, of : T::Field)
      new.group_sum_text(by, of)
    end

    {% for name in %w[min_text max_text avg_text group_count] %}
      def self.{{ name.id }}(field : T::Field)
        new.{{ name.id }}(field)
      end

      def self.{{ name.id }}(db : ::SugarORM::Handle, field : T::Field)
        new.{{ name.id }}(db, field)
      end
    {% end %}

    def self.each_batch(size : Int32 = 1000, &)
      new.each_batch(size) { |batch| yield batch }
    end

    def self.each_batch(db : ::SugarORM::Handle, size : Int32 = 1000, &)
      new.each_batch(db, size) { |batch| yield batch }
    end

    def self.page(size : Int32,
                  after : T::PrimaryKey? = nil,
                  direction : Symbol = :asc,
                  *,
                  before : T::PrimaryKey? = nil)
      new.page(size, after, direction, before: before)
    end

    def self.page(db : ::SugarORM::Handle,
                  size : Int32,
                  after : T::PrimaryKey? = nil,
                  direction : Symbol = :asc,
                  *,
                  before : T::PrimaryKey? = nil)
      new.page(db, size, after, direction, before: before)
    end

    def self.limit(count : Int32)
      new.limit(count)
    end

    def self.offset(count : Int32)
      new.offset(count)
    end

    def self.lock(strength : Symbol = :update, *, wait : Symbol = :wait)
      new.lock(strength, wait: wait)
    end

    {% for name in %w[to_a first first! count exists? delete_all] %}
      def self.{{ name.id }}
        new.{{ name.id }}
      end

      def self.{{ name.id }}(db : ::SugarORM::Handle)
        new.{{ name.id }}(db)
      end
    {% end %}

    def self.each(&) : Nil
      new.each { |record| yield record }
    end

    def self.each(db : ::SugarORM::Handle, &) : Nil
      new.each(db) { |record| yield record }
    end

    def self.find(id : T::PrimaryKey)
      new.find(id)
    end

    def self.find(db : ::SugarORM::Handle, id : T::PrimaryKey)
      new.find(db, id)
    end

    def self.find!(id : T::PrimaryKey)
      new.find!(id)
    end

    def self.find!(db : ::SugarORM::Handle, id : T::PrimaryKey)
      new.find!(db, id)
    end

    private def order_by_primary_key : self
      order = %("#{T.__sugar_primary_key}" ASC)
      self.class.new(@clauses.copy_with(orders: [order]), @preloads)
    end

    private def direction_sql(direction : Symbol) : String
      case direction
      when :asc  then "ASC"
      when :desc then "DESC"
      else
        raise ArgumentError.new(
          "order_by direction must be :asc or :desc, not #{direction.inspect}"
        )
      end
    end

    private def lock_sql(strength : Symbol, wait : Symbol) : String
      clause = case strength
               when :update        then "FOR UPDATE"
               when :no_key_update then "FOR NO KEY UPDATE"
               when :share         then "FOR SHARE"
               when :key_share     then "FOR KEY SHARE"
               else
                 raise ArgumentError.new(
                   "lock strength must be :update, :no_key_update, :share or :key_share, " \
                   "not #{strength.inspect}"
                 )
               end
      case wait
      when :wait        then clause
      when :nowait      then "#{clause} NOWAIT"
      when :skip_locked then "#{clause} SKIP LOCKED"
      else
        raise ArgumentError.new(
          "lock wait must be :wait, :nowait or :skip_locked, not #{wait.inspect}"
        )
      end
    end

    private def refuse_lock(terminal : String) : Nil
      return unless @clauses.lock
      raise ArgumentError.new("#{terminal} does not lock rows; remove .lock from this query")
    end

    private def refuse_lock_with_joins : Nil
      return if @clauses.joins.empty? || !@clauses.lock
      raise ArgumentError.new(
        "a query with joins does not lock rows; narrow by a parent query, " \
        "where(<belongs_to>: parent), to lock them"
      )
    end

    # What `each_batch` and `page` refuse: a query that already orders or limits, and a size
    # that reads no row.
    private def refuse_page(columns : Array(String), size : Int32, direction : Symbol, both) : Nil
      order = columns.empty? ? "the primary key" : "#{columns.join(", ")} and the primary key"
      refuse_keyset("page", size, order)
      unless direction.in?(:asc, :desc)
        raise ArgumentError.new("page direction must be :asc or :desc, not #{direction.inspect}")
      end
      raise ArgumentError.new("page takes after: or before:, not both") if both
    end

    private def refuse_keyset(terminal : String,
                              size : Int32,
                              order : String = "the primary key") : Nil
      unless @clauses.orders.empty? && @clauses.limit.nil? && @clauses.offset.nil?
        raise ArgumentError.new(
          "#{terminal} orders by #{order} and sets its own limit; " \
          "remove order_by, limit and offset from this query"
        )
      end
      raise ArgumentError.new("#{terminal} takes a size of at least 1") if size < 1
    end

    # The rows past *cursor* (`>` ascending, `<` descending) in the order of *columns*, then
    # the primary key, both in *direction*, at most *count* of them and without preloads. A
    # row value compares several columns at once, so one btree index on them all serves it.
    private def keyset_rows(columns : Array(String),
                            cursor : Array(Value)?,
                            direction : Symbol,
                            count : Int32) : Array(T)
      table = T.__sugar_quoted_table
      names = (columns + [T.__sugar_primary_key]).map { |column| %(#{table}."#{column}") }
      conditions = @clauses.conditions
      if cursor
        operator = direction == :asc ? ">" : "<"
        sql = if names.size == 1
                "#{names[0]} #{operator} ?"
              else
                "(#{names.join(", ")}) #{operator} (#{Array.new(names.size, "?").join(", ")})"
              end
        conditions += [::SugarORM::Condition.new(sql, cursor)]
      end
      orders = names.map { |name| "#{name} #{direction_sql(direction)}" }
      clauses = @clauses.copy_with(conditions: conditions, orders: orders, limit: count)
      self.class.new(clauses, @preloads).__sugar_rows
    end

    # This query past the cursor *after* (`>` ascending, `<` descending) in primary-key order,
    # limited to *count* rows.
    private def keyset(after : T::PrimaryKey?, direction : Symbol, count : Int32) : self
      key = %(#{T.__sugar_quoted_table}."#{T.__sugar_primary_key}")
      conditions = @clauses.conditions
      if after
        operator = direction == :asc ? ">" : "<"
        conditions += [::SugarORM::Condition.new("#{key} #{operator} ?", [after] of Value)]
      end
      order = "#{key} #{direction_sql(direction)}"
      clauses = @clauses.copy_with(conditions: conditions, orders: [order], limit: count)
      self.class.new(clauses, @preloads)
    end

    private def refuse_lock_outside_transaction : Nil
      return unless @clauses.lock
      return if ::SugarORM::Repo.in_transaction?
      raise ::SugarORM::Error.new(
        "#{T} query locks its rows (#{@clauses.lock}), but no transaction is open, " \
        "so the lock would end with the statement.\n" \
        "Remediation: run it inside SugarORM::Repo.transaction { … }."
      )
    end

    private def source(order : Bool = true) : String
      String.build { |io| write_source(io, order) }
    end

    # The query's conditions, led by its tenant's when `T` is tenanted. The
    # scope applies when the query runs, so no chained call can remove it.
    private def conditions : Array(::SugarORM::Condition)
      {% if T.has_constant?(:SUGAR_TENANT) %}
        if tenant = T.__sugar_tenant_scope
          scope = ::SugarORM::Condition.column(T.__sugar_tenant_column, tenant)
          return [scope] + @clauses.conditions
        end
      {% end %}
      @clauses.conditions
    end

    # The FROM list, joins included, then the filters, numbering the `?` of both in one
    # sequence. With *numbered* false each fragment keeps its `?` binds, for a subquery whose
    # binds the enclosing query numbers in sequence with its own.
    private def write_source(io : IO, order : Bool, numbered : Bool = true) : Nil
      numbers = ::SugarORM::PlaceholderCounter.new
      io << T.__sugar_quoted_table
      @clauses.joins.each do |join|
        io << ' ' << (numbered ? numbers.number(join.sql) : join.sql)
      end
      write_filters(io, order, numbered, numbers)
    end

    private def write_filters(io : IO,
                              order : Bool,
                              numbered : Bool,
                              numbers : ::SugarORM::PlaceholderCounter) : Nil
      predicates = conditions
      unless predicates.empty?
        io << " WHERE "
        predicates.join(io, " AND ") do |condition, inner|
          inner << (numbered ? numbers.number(condition.sql) : condition.sql)
        end
      end
      io << " ORDER BY " << @clauses.orders.join(", ") if order && !@clauses.orders.empty?
      if limit = @clauses.limit
        io << " LIMIT " << limit
      end
      if offset = @clauses.offset
        io << " OFFSET " << offset
      end
    end
  end
end
