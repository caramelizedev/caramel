require "db"
require "pg"
require "./catalog"

class Fiber
  # The connection (and transaction) SugarORM uses for work in this fiber;
  # set only by SugarORM::Repo.bind and SugarORM::Repo.transaction.
  property __sugar_connection : ::DB::Connection? = nil
  property __sugar_transaction : ::DB::Transaction? = nil
end

module SugarORM
  # Every bind value SugarORM sends: crystal-db scalars, UUIDs and the arrays used by
  # `= ANY($n)`.
  alias Value = ::DB::Any | ::UUID | Array(String) | Array(Int32) | Array(Int64) |
                Array(::UUID) | Array(Float64) | Array(Bool) | Array(Time) | Array(String?)

  # A primary key's value: a schema is keyed by a UUID or an Int64.
  alias Key = ::Int64 | ::UUID

  # An explicit database handle for the `(db, ...)` overloads.
  alias Handle = ::DB::Database | ::DB::Connection

  class Error < Exception
  end

  class ConfigurationError < Error
  end

  class NotFound < Error
  end

  class ShapeError < Error
  end

  # PostgreSQL SQLSTATE 23505 raised by any Repo statement.
  class UniqueViolation < Error
    getter table : String?
    getter constraint : String?
    getter columns : Array(String)

    def initialize(message : String?,
                   @table : String?,
                   @constraint : String?,
                   @columns : Array(String),
                   cause : Exception? = nil)
      super(message, cause)
    end

    def self.from(error : PQ::PQError) : self
      detail = error.field_message(:detail) || ""
      columns = detail.match(/\AKey \(([^)]*)\)=/).try(&.[1].split(", ")) || [] of String
      table = error.field_message(:table_name)
      constraint = error.field_message(:constraint_name)
      new(error.message, table, constraint, columns, error)
    end

    # True when the violated index or constraint leads with `column` of `table`.
    def on?(table : String, column : String) : Bool
      return false unless @table.nil? || @table == table
      return true if @columns.first? == column
      @constraint.in?(Catalog.index_name(table, {column}), "#{table}_#{column}_key")
    end
  end

  # PostgreSQL SQLSTATE 23514 raised by any Repo statement.
  class CheckViolation < Error
    getter table : String?
    getter constraint : String?

    def initialize(message : String?,
                   @table : String?,
                   @constraint : String?,
                   cause : Exception? = nil)
      super(message, cause)
    end

    def self.from(error : PQ::PQError) : self
      table = error.field_message(:table_name)
      constraint = error.field_message(:constraint_name)
      new(error.message, table, constraint, error)
    end
  end

  # PostgreSQL SQLSTATE 23503 raised by any Repo statement: a row refers to a
  # missing one, or a row still referred to was deleted.
  class ForeignKeyViolation < Error
    getter table : String?
    getter constraint : String?
    getter columns : Array(String)

    def initialize(message : String?,
                   @table : String?,
                   @constraint : String?,
                   @columns : Array(String) = [] of String,
                   cause : Exception? = nil)
      super(message, cause)
    end

    def self.from(error : PQ::PQError) : self
      detail = error.field_message(:detail) || ""
      columns = detail.match(/\AKey \(([^)]*)\)=/).try(&.[1].split(", ")) || [] of String
      table = error.field_message(:table_name)
      constraint = error.field_message(:constraint_name)
      new(error.message, table, constraint, columns, error)
    end

    # True when a row of `table` names, in *column*, a row that does not exist: the
    # violated key is SugarORM's `fk_<table>_<column>`, PostgreSQL's default name for it, or
    # the one key of that column. A tenant's key also holds the tenant column.
    def on?(table : String, column : String) : Bool
      return false unless @table.nil? || @table == table
      names = {"fk_#{table}_#{column}", "#{table}_#{column}_fkey"}.map { |name| truncated(name) }
      return true if @constraint.in?(names)
      @columns == [column]
    end

    # PostgreSQL keeps the first 63 bytes of a name.
    private def truncated(name : String) : String
      name.bytesize <= 63 ? name : name.byte_slice(0, 63)
    end
  end

  # A transaction PostgreSQL rolled back because it conflicted with another:
  # running it again can succeed. `Repo.transaction(retries:)` does so.
  abstract class TransactionConflict < Error
  end

  # PostgreSQL SQLSTATE 40001, raised by a statement or by COMMIT.
  class SerializationFailure < TransactionConflict
    def self.from(error : PQ::PQError) : self
      new(error.message, error)
    end
  end

  # PostgreSQL SQLSTATE 40P01: this transaction was the deadlock's victim.
  class DeadlockDetected < TransactionConflict
    def self.from(error : PQ::PQError) : self
      new(error.message, error)
    end
  end

  # Unset keyword arguments in generated signatures.
  struct Unset
  end

  UNSET = Unset.new

  module Repo
    @@database : ::DB::Database? = nil
    @@statements_executed = 0_i64

    def self.database=(database : ::DB::Database) : ::DB::Database
      @@database = database
    end

    def self.database : ::DB::Database
      @@database || raise ConfigurationError.new(
        "SugarORM::Repo.database is not configured.\n" \
        "Remediation: set `SugarORM::Repo.database = Caramel::Database.open(url)` " \
        "once during boot."
      )
    end

    # Statements SugarORM has sent in this process. Specs compare deltas to
    # prove query counts; BEGIN, COMMIT and SAVEPOINT are not counted.
    def self.statements_executed : Int64
      @@statements_executed
    end

    # Runs the block with `connection` bound to the current fiber: all SugarORM
    # work in the block, and `Repo.connection`, uses it.
    def self.bind(connection : ::DB::Connection, &)
      transaction = Fiber.current.__sugar_transaction
      transaction = nil unless transaction && transaction.connection.same?(connection)
      within(connection, transaction) { yield }
    end

    # Like `bind(connection)` for a transaction opened elsewhere: nested
    # `Repo.transaction` calls become savepoints inside it.
    def self.bind(transaction : ::DB::Transaction, &)
      within(transaction.connection, transaction) { yield }
    end

    # Runs the block against an explicit handle (the `(db, ...)` overloads).
    # One `yield`, so each caller's block is compiled once.
    def self.using(db : Handle, &)
      connection = db.is_a?(::DB::Connection) ? db : db.checkout
      begin
        bind(connection) { yield }
      ensure
        connection.release unless db.is_a?(::DB::Connection)
      end
    end

    # The only supported way to reach the current (bound or transaction)
    # connection. Unbound work checks a connection out of the pool and returns
    # it afterwards, as `DB::Database#using_connection` does, with one `yield`.
    def self.connection(& : ::DB::Connection -> R) : R forall R
      bound = Fiber.current.__sugar_connection
      connection = bound || observe_checkout { database.checkout }
      begin
        yield connection
      ensure
        connection.release unless bound
      end
    end

    # The isolation levels `transaction(isolation:)` takes, as PostgreSQL names them.
    ISOLATION_LEVELS = {
      read_committed:  "READ COMMITTED",
      repeatable_read: "REPEATABLE READ",
      serializable:    "SERIALIZABLE",
    }

    # Runs the block in a transaction; a nested call opens a savepoint. Raising
    # rolls back and re-raises, except `Repo.rollback`, which returns nil.
    #
    # `retries:` opts in to running the block again, on a fresh connection and
    # transaction, when PostgreSQL rolls it back for a conflict
    # (`TransactionConflict`: a serialization failure or a deadlock). It runs at
    # most `retries` more times and re-raises the last conflict. The block must
    # be safe to run again: whatever it did outside the database is not undone.
    #
    # `isolation:` sets the level, `:read_committed`, `:repeatable_read` or `:serializable`,
    # before the block's first statement; without it the transaction has the server's
    # default, READ COMMITTED unless configured otherwise. A savepoint keeps its
    # transaction's level, so a nested call that names another raises `ArgumentError`.
    # `read_only: true` refuses writes to tables other than temporary ones, in the
    # transaction or only in the savepoint a nested call opens.
    def self.transaction(retries : Int32 = 0,
                         isolation : Symbol? = nil,
                         read_only : Bool = false,
                         &)
      raise ArgumentError.new("retries must not be negative") if retries < 0
      level = isolation.try { |name| isolation_level(name) }
      if current = Fiber.current.__sugar_transaction
        if retries > 0
          raise ArgumentError.new(
            "Repo.transaction(retries:) runs only outside a transaction: " \
            "a savepoint cannot retry what its transaction already did")
        end
        refuse_other_level(current.connection, isolation, level) if level
        current.transaction do |nested|
          set_mode(nested.connection, nil, read_only)
          within(nested.connection, nested) { yield }
        end
      else
        attempts = 0
        loop do
          break outermost(level, read_only) { yield }
        rescue error : TransactionConflict
          attempts += 1
          raise error if attempts > retries
        end
      end
    end

    # The outermost transaction. COMMIT can fail on its own (SQLSTATE 40001), so
    # an error the block did not raise is mapped here.
    private def self.outermost(level : String?, read_only : Bool, &)
      connection do |connection|
        connection.transaction do |transaction|
          set_mode(connection, level, read_only)
          within(connection, transaction) { yield }
        end
      end
    rescue error : PQ::PQError
      raise mapped(error)
    end

    private def self.isolation_level(name : Symbol) : String
      ISOLATION_LEVELS.each { |key, level| return level if key == name }
      raise ArgumentError.new(
        "isolation must be :read_committed, :repeatable_read or :serializable, " \
        "not #{name.inspect}")
    end

    # SET TRANSACTION, the first statement of the transaction or savepoint it opens, when the
    # caller asked for a level or for read only. Like BEGIN, it is not counted.
    private def self.set_mode(connection : ::DB::Connection,
                              level : String?,
                              read_only : Bool) : Nil
      modes = [] of String
      modes << "ISOLATION LEVEL #{level}" if level
      modes << "READ ONLY" if read_only
      connection.exec("SET TRANSACTION #{modes.join(" ")}") unless modes.empty?
    end

    # A savepoint runs at its transaction's level; asking for another is a mistake the caller
    # can see, where PostgreSQL would refuse it as `must not be called in a subtransaction`.
    private def self.refuse_other_level(connection : ::DB::Connection,
                                        isolation : Symbol?,
                                        level : String) : Nil
      current = connection.query_one("SELECT current_setting('transaction_isolation')", as: String)
      return if current.upcase == level
      raise ArgumentError.new(
        "Repo.transaction(isolation: #{isolation.inspect}) runs inside a transaction at " \
        "#{current}, and a savepoint keeps its transaction's level.\n" \
        "Remediation: pass isolation: to the outermost Repo.transaction; in a Corretto " \
        "example, which runs in a savepoint, tag the example `catalog`.")
    end

    def self.rollback : NoReturn
      raise ::DB::Rollback.new
    end

    def self.in_transaction? : Bool
      !Fiber.current.__sugar_transaction.nil?
    end

    def self.exec(sql : String, args : Array(Value) = [] of Value) : ::DB::ExecResult
      connection do |connection|
        observe(sql, args) { |tagged| statement { connection.exec(tagged, args: args) } }
      end
    end

    # Yields the open result set, positioned before the first row.
    def self.query(sql : String,
                   args : Array(Value),
                   & : ::DB::ResultSet -> R) : R forall R
      connection do |connection|
        observe(sql, args) do |tagged|
          statement { connection.query(tagged, args: args) { |rows| yield rows } }
        end
      end
    end

    def self.query_all(sql : String,
                       args : Array(Value),
                       & : ::DB::ResultSet -> R) : Array(R) forall R
      query(sql, args) do |rows|
        results = [] of R
        rows.each { results << yield rows }
        results
      end
    end

    def self.query_one?(sql : String,
                        args : Array(Value),
                        & : ::DB::ResultSet -> R) : R? forall R
      query(sql, args) do |rows|
        rows.move_next ? yield rows : nil
      end
    end

    def self.insert(changeset : Changeset)
      changeset.__sugar_insert
      changeset
    end

    def self.update(changeset : Changeset)
      changeset.__sugar_update
      changeset
    end

    # Inserts every changeset, all of one class, in one statement per set of columns they write,
    # inside one transaction (a savepoint inside an open one). Each is validated as `insert`
    # validates it; when one is invalid none is written and false is returned. Each saved
    # changeset holds its record. A changeset class that declares `upsert` upserts.
    def self.insert_all(changesets : Array(C)) : Bool forall C
      C.__sugar_insert_all(changesets)
    end

    # Deletes the changeset's record; a missing row becomes a `_base` error.
    def self.delete(changeset : Changeset)
      changeset.__sugar_delete
      changeset
    end

    def self.delete(record : Schema) : Bool
      schema = record.class
      args = [record.__sugar_primary_value] of Value
      sql = "DELETE FROM #{schema.__sugar_quoted_table} " \
            "WHERE \"#{schema.__sugar_primary_key}\" = $1#{SugarORM.tenant_filter(schema, args)}"
      exec(sql, args).rows_affected == 1
    end

    {% for name in %w[insert update delete insert_all] %}
      def self.{{ name.id }}(db : Handle, target)
        using(db) { {{ name.id }}(target) }
      end
    {% end %}

    # Runs one statement. `caramel/crema` replaces it to time the statement and
    # to hand the block SQL that carries a leading comment naming the code that
    # ran it. SugarORM alone yields *sql* as written.
    private def self.observe(sql : String, args : Array(Value), & : String -> R) : R forall R
      yield sql
    end

    # Checks a connection out of the pool. `caramel/crema` replaces it to time
    # the wait.
    private def self.observe_checkout(& : -> ::DB::Connection) : ::DB::Connection
      yield
    end

    private def self.statement(&)
      @@statements_executed += 1
      yield
    rescue error : PQ::PQError
      raise mapped(error)
    end

    private def self.mapped(error : PQ::PQError) : Exception
      case error.field_message(:code)
      when "23503" then ForeignKeyViolation.from(error)
      when "23505" then UniqueViolation.from(error)
      when "23514" then CheckViolation.from(error)
      when "40001" then SerializationFailure.from(error)
      when "40P01" then DeadlockDetected.from(error)
      else              error
      end
    end

    private def self.within(connection : ::DB::Connection,
                            transaction : ::DB::Transaction?,
                            &)
      fiber = Fiber.current
      previous_connection = fiber.__sugar_connection
      previous_transaction = fiber.__sugar_transaction
      fiber.__sugar_connection = connection
      fiber.__sugar_transaction = transaction
      begin
        yield
      ensure
        fiber.__sugar_connection = previous_connection
        fiber.__sugar_transaction = previous_transaction
      end
    end
  end
end
