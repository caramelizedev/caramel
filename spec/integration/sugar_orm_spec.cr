require "spec"
require "../../src/caramel/database"
require "../../src/sugar_orm"

# Only scripts/check integration supplies these URLs for its newly owned cluster.
owner_url = ENV["CARAMEL_OWNED_SPEC_URL"]? ||
            raise "Run scripts/check integration; no owned test database provided"
runtime_url = ENV["CARAMEL_OWNED_MODEL_RUNTIME_URL"]? ||
              raise "Run scripts/check integration; no runtime role URL provided"

module SugarSpec
  struct Team < SugarORM::Schema
    schema "sugar_teams" do
      field id : Int64, primary: true
      field name : String
      field seats : Int32 = 5
      field archived : Bool = false
      field billing_email : String?
      timestamps
      has_many users : User
      belongs_to owner : User?
      has_one profile : Profile
      index :name, unique: true
    end

    scope active { where(archived: false) }
    scope larger_than(seats : Int32) { where("seats > ?", seats) }
  end

  struct User < SugarORM::Schema
    schema "sugar_users" do
      field id : Int64, primary: true
      field email : String
      field score : Float64?
      belongs_to team : Team
      timestamps
      has_many notes : Note
      index :email, unique: true
    end
  end

  struct Note < SugarORM::Schema
    schema "sugar_notes" do
      field id : Int64, primary: true
      field body : String
      belongs_to user : User
    end
  end

  struct Profile < SugarORM::Schema
    schema "sugar_profiles" do
      field id : Int64, primary: true
      field bio : String
      belongs_to team : Team
    end
  end

  # A category may sit under another; its key to itself is SugarORM's, `fk_<table>_parent_id`.
  struct Category < SugarORM::Schema
    schema "sugar_categories" do
      field id : Int64, primary: true
      field name : String
      belongs_to parent : Category?
      has_many children : Category, foreign_key: :parent_id
    end
  end

  # An address is unique among the logins that are not deleted.
  struct Login < SugarORM::Schema
    schema "sugar_logins" do
      field id : Int64, primary: true
      field email : String
      field deleted_at : Time?
      index :email, unique: true, where: "deleted_at IS NULL"
    end
  end

  record Rate, text : String

  module RateCodec
    def self.sql_type : String
      "numeric(30,10)"
    end

    def self.encode(value : Rate) : String
      value.text
    end

    def self.decode(text : String) : Rate
      Rate.new(text)
    end
  end

  record Snapshot, label : String, history : Array(Hash(String, String)) do
    include JSON::Serializable
  end

  struct Quote < SugarORM::Schema
    schema "sugar_quotes" do
      field id : Int64, primary: true
      field rate : Rate, codec: RateCodec
      field fee : Rate?, codec: RateCodec
      field snapshot : Snapshot, codec: SugarORM::JSONB(Snapshot)
      field notes : JSON::Any?, codec: SugarORM::JSONB(JSON::Any)
      index :snapshot, gin: true
    end
  end

  # A ledger and its entries both have a jsonb meta, so a join holds two columns of one name.
  struct Ledger < SugarORM::Schema
    schema "sugar_ledgers" do
      field id : Int64, primary: true
      field meta : JSON::Any, codec: SugarORM::JSONB(JSON::Any)
      has_many entries : Entry
    end
  end

  struct Entry < SugarORM::Schema
    schema "sugar_entries" do
      field id : Int64, primary: true
      field meta : JSON::Any, codec: SugarORM::JSONB(JSON::Any)
      belongs_to ledger : Ledger
    end
  end

  struct Deadline < SugarORM::Schema
    schema "sugar_deadlines" do
      field id : Int64, primary: true
      field due_on : SugarORM::Date, codec: SugarORM::DateCodec
      field done_on : SugarORM::Date?, codec: SugarORM::DateCodec
    end
  end

  enum ParcelStatus
    Pending
    Shipped
    OnHold
  end

  struct Parcel < SugarORM::Schema
    schema "sugar_parcels" do
      field id : Int64, primary: true
      field status : ParcelStatus
      field returned_as : ParcelStatus?, words: {pending: "waiting"}
    end
  end

  struct Shelf < SugarORM::Schema
    schema "sugar_shelves" do
      field id : Int64, primary: true
      field stock : Int32 = 0
      field reserved : Int32 = 0
      check stock: 0..10
      check :reserved_within_stock, "reserved <= stock"
    end
  end

  struct Sale < SugarORM::Schema
    schema "sugar_sales" do
      field id : Int64, primary: true
      field tea_id : Int64
      field sold : Int32 = 0
      field closed_at : Time?
      field lock_version : Int32, version: true
      timestamps
      index :tea_id, unique: true
    end
  end

  class Sale::Count < SugarORM::Changeset(Sale)
    param sold : Int32
    param lock_version : Int32
  end

  class Sale::Record < SugarORM::Changeset(Sale)
    param tea_id : Int64
    param sold : Int32
    upsert on: :tea_id, update: [:sold]
  end

  class Sale::Seed < SugarORM::Changeset(Sale)
    param tea_id : Int64
    param sold : Int32
    upsert on: :tea_id
  end

  class Sale::Open < SugarORM::Changeset(Sale)
    param tea_id : Int64
    param sold : Int32
    param closed_at : Time?

    def validate(cs)
      tea = cs.changes["tea_id"]?.as?(Int64)
      cs.add_error(:tea_id, "must be positive") if tea && tea <= 0
    end
  end

  alias Preloads = NamedTuple(users: Array(User), owner: User?, profile: Profile?)
  alias ScopedPreloads = NamedTuple(users: Array(User), profile: Profile?)

  class Team::UpdateChangeset < SugarORM::Changeset(Team)
    param seats : Int32
    param billing_email : String?

    def validate(cs)
      cs.validate_greater_than(:seats, 0)
      cs.validate_format(:billing_email, /\A[^@\s]+@[^@\s]+\z/)
    end
  end

  class User::CreateChangeset < SugarORM::Changeset(User)
    param email : String
    param team_id : Int64

    def validate(cs)
      cs.validate_format(:email, /@/)
      cs.unique_constraint(:email, "is already registered")
    end
  end

  class User::Invite < SugarORM::Changeset(User)
    param email : String
    param team_id : Int64

    def validate(cs)
      cs.foreign_key_constraint(:team_id, "names no team")
    end
  end

  class Parcel::Dispatch < SugarORM::Changeset(Parcel)
    param status : ParcelStatus

    def validate(cs)
      cs.validate_inclusion(:status, in: [ParcelStatus::Shipped, ParcelStatus::OnHold])
    end
  end

  class Shelf::CreateChangeset < SugarORM::Changeset(Shelf)
    param stock : Int32
    param reserved : Int32

    def validate(cs)
      cs.check_constraint(:stock)
      cs.check_constraint(:reserved_within_stock, on: :reserved, message: "exceeds stock")
    end
  end

  def self.with_tables(owner_url : String, runtime_url : String, &)
    owner = Caramel::Database.open(owner_url)
    runtime = Caramel::Database.open(runtime_url)
    SugarORM::Repo.database = runtime
    begin
      owner.exec(<<-SQL)
        CREATE TABLE sugar_teams (
          id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
          name text NOT NULL,
          seats integer NOT NULL DEFAULT 5,
          archived boolean NOT NULL DEFAULT false,
          billing_email text,
          created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
          owner_id bigint
        )
        SQL
      owner.exec("CREATE UNIQUE INDEX index_sugar_teams_on_name ON sugar_teams (name)")
      owner.exec(<<-SQL)
        CREATE TABLE sugar_users (
          id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
          email text NOT NULL,
          score double precision,
          team_id bigint NOT NULL REFERENCES sugar_teams (id),
          created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
        )
        SQL
      owner.exec("CREATE UNIQUE INDEX index_sugar_users_on_email ON sugar_users (email)")
      profiles = "CREATE TABLE sugar_profiles (" \
                 "id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, " \
                 "bio text NOT NULL, " \
                 "team_id bigint NOT NULL REFERENCES sugar_teams (id))"
      owner.exec(profiles)
      quotes = "CREATE TABLE sugar_quotes (" \
               "id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, " \
               "rate numeric(30,10) NOT NULL, fee numeric(30,10), snapshot jsonb NOT NULL, " \
               "notes jsonb)"
      owner.exec(quotes)
      SugarSpec::Quote.__sugar_table.indexes.each do |index|
        add = SugarORM::Differ::AddIndex.new("sugar_quotes", index, concurrently: false)
        owner.exec(SugarORM::DDL.render(add))
      end
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Ledger.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Entry.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Deadline.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Shelf.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Parcel.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Sale.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Category.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Note.__sugar_table))
      owner.exec(SugarORM::DDL.create_table(SugarSpec::Login.__sugar_table))
      SugarSpec::Login.__sugar_table.indexes.each do |index|
        owner.exec(SugarORM::DDL.render(SugarORM::Differ::AddIndex.new("sugar_logins", index,
          concurrently: false)))
      end
      SugarSpec::Sale.__sugar_table.indexes.each do |index|
        add = SugarORM::Differ::AddIndex.new("sugar_sales", index, concurrently: false)
        owner.exec(SugarORM::DDL.render(add))
      end
      tables = "sugar_teams, sugar_users, sugar_profiles, sugar_quotes, sugar_shelves, " \
               "sugar_sales, sugar_deadlines, sugar_parcels, sugar_categories, sugar_notes, " \
               "sugar_logins, sugar_ledgers, sugar_entries"
      sequences = "sugar_teams_id_seq, sugar_users_id_seq, sugar_profiles_id_seq, " \
                  "sugar_quotes_id_seq, sugar_shelves_id_seq, sugar_sales_id_seq, " \
                  "sugar_deadlines_id_seq, sugar_parcels_id_seq, sugar_categories_id_seq, " \
                  "sugar_notes_id_seq, sugar_logins_id_seq, sugar_ledgers_id_seq, " \
                  "sugar_entries_id_seq"
      owner.exec("GRANT SELECT, INSERT, UPDATE, DELETE ON #{tables} TO caramel_model_spec")
      owner.exec("GRANT USAGE, SELECT ON SEQUENCE #{sequences} TO caramel_model_spec")
      yield owner, runtime
    ensure
      owner.exec("DROP TABLE IF EXISTS sugar_entries, sugar_ledgers, sugar_logins, sugar_notes, " \
                 "sugar_categories, " \
                 "sugar_parcels, sugar_deadlines, sugar_sales, sugar_shelves, sugar_quotes, " \
                 "sugar_profiles, sugar_users, sugar_teams")
      runtime.close
      owner.close
    end
  end

  def self.statements(&) : Int64
    before = SugarORM::Repo.statements_executed
    yield
    SugarORM::Repo.statements_executed - before
  end

  # Blocks until some backend waits for a lock, or raises after five seconds.
  def self.await_lock_wait(owner : DB::Database) : Nil
    deadline = Time.instant + 5.seconds
    until owner.scalar("SELECT count(*) FROM pg_locks WHERE NOT granted").as(Int64) >= 1
      raise "no backend waited for a lock within 5 seconds" if Time.instant > deadline
      sleep 10.milliseconds
    end
  end

  # Runs *first* in a transaction on one pool connection, then *second* in a transaction on
  # another, once *first* holds what *second* will wait for. *second* is released only after
  # the database shows a waiter; then *first* ends, by committing or, with *rollback*, by
  # rolling back. Both connections are proven distinct by their backend pids.
  def self.contend(owner : DB::Database,
                   first : Proc,
                   second : Proc,
                   rollback : Bool = false) : Nil
    pids = Channel(Int32).new(2)
    ready = Channel(Nil).new
    release = Channel(Nil).new(1)
    first_done = Channel(Exception?).new
    second_done = Channel(Exception?).new
    spawn do
      signalled = false
      error = nil
      begin
        SugarORM::Repo.transaction do
          pids.send(backend_pid)
          first.call
          signalled = true
          ready.send(nil)
          release.receive
          SugarORM::Repo.rollback if rollback
        end
      rescue ex
        error = ex
        ready.send(nil) unless signalled
      end
      first_done.send(error)
    end
    ready.receive
    spawn do
      error = nil
      begin
        SugarORM::Repo.transaction do
          pids.send(backend_pid)
          second.call
        end
      rescue ex
        error = ex
      end
      second_done.send(error)
    end
    begin
      await_lock_wait(owner)
    ensure
      release.send(nil)
    end
    errors = [first_done.receive, second_done.receive].compact
    raise errors.first unless errors.empty?
    [pids.receive, pids.receive].uniq.size.should eq(2)
  end

  # Runs *hold* in a transaction on one pool connection, then the block in a transaction on
  # another while the first is still open, and ends the first once the block returns.
  def self.while_held(hold : Proc, *, transaction : Bool = true, &) : Nil
    held = Channel(Exception?).new(1)
    release = Channel(Nil).new(1)
    done = Channel(Nil).new
    spawn do
      begin
        SugarORM::Repo.transaction do
          hold.call
          held.send(nil)
          release.receive
        end
      rescue ex
        held.send(ex)
      end
      done.send(nil)
    end
    if error = held.receive
      raise error
    end
    begin
      transaction ? SugarORM::Repo.transaction { yield } : yield
    ensure
      release.send(nil)
      done.receive
    end
  end

  def self.backend_pid : Int32
    SugarORM.sql("SELECT pg_backend_pid() AS pid", as: {pid: Int32}).first[:pid]
  end

  # Locks team *a* then updates *b* on one connection, and the reverse on another, once each
  # holds its first row, so PostgreSQL finds a deadlock and aborts one. Each runs under
  # `Repo.transaction(retries:)`; the first attempt alone takes part in the rendezvous.
  # Returns each side's error and how many attempts it ran.
  def self.cross_update(a : Int64, b : Int64, retries : Int32) : Array({Exception?, Int32})
    holding = Channel(Nil).new(2)
    proceed = Channel(Nil).new(2)
    finished = Channel({Exception?, Int32}).new(2)
    [{a, b}, {b, a}].each do |held, wanted|
      spawn do
        attempts = 0
        error = nil
        begin
          SugarORM::Repo.transaction(retries: retries) do
            attempts += 1
            Team.query.lock.find!(held)
            if attempts == 1
              holding.send(nil)
              proceed.receive
            end
            Team.query.lock.find!(wanted).update!(seats: 7)
          end
        rescue ex
          error = ex
        end
        finished.send({error, attempts})
      end
    end
    2.times { holding.receive }
    2.times { proceed.send(nil) }
    [finished.receive, finished.receive]
  end
end

# The names of the teams `query` returns, in its order.
private def names(query) : Array(String)
  query.to_a.map(&.name)
end

# A DO NOTHING upsert of tea 9 selling *sold*.
private def upsert_seed(sold : Int32) : SugarSpec::Sale::Seed
  SugarSpec::Sale::Seed.new(tea_id: 9_i64, sold: sold)
end

# A DO UPDATE upsert of tea 9 selling *sold*.
private def upsert_record(sold : Int32) : SugarSpec::Sale::Record
  SugarSpec::Sale::Record.new(tea_id: 9_i64, sold: sold)
end

describe "SugarORM with PostgreSQL" do
  it "runs as a restricted role that can write rows but cannot create tables" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      role = SugarORM.sql("SELECT current_user::text AS name", as: {name: String})
      role.should eq([{name: "caramel_model_spec"}])
      forbidden = "CREATE TABLE sugar_forbidden (id integer)"
      expect_raises(PQ::PQError, /permission denied/) { SugarORM.sql_exec(forbidden) }
    end
  end

  it "creates, updates and deletes through the facade and explicit changesets" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      team = SugarSpec::Team.create!(name: "Acme")
      team.id.should be > 0
      team.seats.should eq(5)
      team.archived.should be_false
      team.billing_email.should be_nil

      duplicate = SugarSpec::Team.create(name: "Acme")
      duplicate.saved?.should be_false
      duplicate.errors.should eq({"name" => ["has already been taken"]})
      taken = "SugarSpec::Team::DefaultChangeset is invalid: name has already been taken"
      expect_raises(SugarORM::Invalid, taken) { SugarSpec::Team.create!(name: "Acme") }

      unnamed = SugarSpec.statements do
        SugarSpec::Team.create(seats: 3).errors.should eq({"name" => ["is required"]})
      end
      unnamed.should eq(0)

      rename = "UPDATE sugar_teams SET name = 'Acme Corp', updated_at = '2000-01-01' " \
               "WHERE id = $1"
      owner.exec(rename, team.id)
      updated = SugarSpec.statements do
        team.update!(seats: 10, billing_email: "billing@acme.com").seats.should eq(10)
      end
      updated.should eq(1)
      stored = SugarSpec::Team.query.find!(team.id)
      stored.name.should eq("Acme Corp")
      stored.billing_email.should eq("billing@acme.com")
      stored.updated_at.should be > Time.utc(2001, 1, 1)

      invalid = stored.update(seats: 0)
      invalid.saved?.should be_false
      invalid.errors.should eq({"seats" => ["must be greater than 0"]})
      expect_raises(SugarORM::Invalid, /seats must be greater than 0/) { stored.update!(seats: -1) }

      explicit = SugarSpec::Team::UpdateChangeset.new(stored, seats: 12)
      SugarORM::Repo.update(explicit).should be(explicit)
      explicit.saved?.should be_true
      explicit.record.seats.should eq(12)
      explicit.record.name.should eq("Acme Corp")
      SugarSpec::Team.query.find!(team.id).seats.should eq(12)

      owner.exec("DELETE FROM sugar_teams WHERE id = $1", team.id)
      stale = stored.update(seats: 20)
      stale.saved?.should be_false
      stale.errors.should eq({"_base" => ["Record no longer exists"]})
      SugarSpec::Team.query.count.should eq(0)

      kept = SugarSpec::Team.create!(name: "Kept")
      doomed = SugarSpec::Team.create!(name: "Doomed")
      doomed.delete.should be_true
      doomed.delete.should be_false
      deletion = SugarORM::Repo.delete(SugarSpec::Team::UpdateChangeset.new(doomed))
      deletion.saved?.should be_false
      deletion.errors.should eq({"_base" => ["Record no longer exists"]})
      SugarSpec::Team.query.to_a.map(&.id).should eq([kept.id])
    end
  end

  it "uses CreateChangeset for create, maps its unique_constraint, and honours explicit handles" do
    SugarSpec.with_tables(owner_url, runtime_url) do |_owner, runtime|
      team = SugarSpec::Team.create!(runtime, name: "Acme Corp")
      user = SugarSpec::User.create!(runtime, email: "founder@caramel.dev", team_id: team.id)
      user.email.should eq("founder@caramel.dev")
      invalid = SugarSpec::User.create(email: "no-at-sign", team_id: team.id)
      invalid.errors.should eq({"email" => ["has invalid format"]})
      duplicate = SugarSpec::User.create(email: "founder@caramel.dev", team_id: team.id)
      duplicate.errors.should eq({"email" => ["is already registered"]})
      SugarSpec::Team::Query.where(name: "Acme Corp").first!(runtime).id.should eq(team.id)
      SugarSpec::User::Query.where(team_id: team.id).count(runtime).should eq(1)
      runtime.using_connection do |connection|
        users = SugarSpec::User::Query.where(team_id: team.id).to_a(connection)
        users.map(&.id).should eq([user.id])
      end
    end
  end

  it "maps a missing belongs_to row to an error on its key, in the default changeset" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      missing = team.id + 1000
      created = SugarSpec::Profile.create(bio: "Lost", team_id: missing)
      created.saved?.should be_false
      created.errors.should eq({"team_id" => ["does not exist"]})

      profile = SugarSpec::Profile.create!(bio: "Found", team_id: team.id)
      move = SugarSpec::Profile::DefaultChangeset.new(profile, team_id: missing)
      moved = SugarORM::Repo.update(move)
      moved.errors.should eq({"team_id" => ["does not exist"]})

      SugarORM::Repo.transaction do
        SugarSpec::Profile.create(bio: "Lost", team_id: missing).saved?.should be_false
        SugarSpec::Profile.create!(bio: "Kept", team_id: team.id)
      end
      SugarSpec::Profile.query.order_by(:bio).to_a.map(&.bio).should eq(["Found", "Kept"])
    end
  end

  it "maps a missing row for a belongs_to param of any changeset, in its own words if given" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      missing = team.id + 1000
      created = SugarSpec::User.create(email: "ann@acme.dev", team_id: missing)
      created.class.should eq(SugarSpec::User::CreateChangeset)
      created.errors.should eq({"team_id" => ["does not exist"]})
      invited = SugarORM::Repo.insert(SugarSpec::User::Invite.new(email: "bo@acme.dev",
        team_id: missing))
      invited.errors.should eq({"team_id" => ["names no team"]})
      SugarSpec::User.query.count.should eq(0)
    end
  end

  it "writes under a savepoint only when the save sets a belongs_to key" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      other = SugarSpec::Team.create!(name: "Brew")
      profile = SugarSpec::Profile.create!(bio: "Roasters", team_id: team.id)
      # A row written under a savepoint carries the savepoint's transaction id, not the
      # transaction's.
      direct = -> do
        sql = "SELECT xmin = pg_current_xact_id()::xid AS direct FROM sugar_profiles"
        SugarORM.sql(sql, as: {direct: Bool}).first[:direct]
      end
      renamed = SugarORM::Repo.transaction do
        changeset = SugarSpec::Profile::DefaultChangeset.new(profile, bio: "Brewers")
        SugarORM::Repo.update(changeset).saved?.should be_true
        direct.call.should be_true
        changeset.record
      end
      SugarORM::Repo.transaction do
        moved = SugarSpec::Profile::DefaultChangeset.new(renamed.not_nil!, team_id: other.id)
        SugarORM::Repo.update(moved).saved?.should be_true
        direct.call.should be_false
      end
      SugarSpec::Profile.query.find!(profile.id).team_id.should eq(other.id)
    end
  end

  it "maps a missing parent of a key to its own table, and still raises deleting a parent" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      root = SugarSpec::Category.create!(name: "Tea")
      SugarSpec::Category.create!(name: "Green", parent_id: root.id)
      orphan = SugarSpec::Category.create(name: "Lost", parent_id: root.id + 1000)
      orphan.errors.should eq({"parent_id" => ["does not exist"]})
      error = expect_raises(SugarORM::ForeignKeyViolation) { root.delete }
      error.constraint.should eq("fk_sugar_categories_parent_id")
      SugarSpec::Category.query.count.should eq(2)
    end
  end

  it "raises ForeignKeyViolation from insert_all, which runs no changeset's mapping" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      error = expect_raises(SugarORM::ForeignKeyViolation) do
        SugarORM::Repo.insert_all([
          SugarSpec::User::CreateChangeset.new(email: "ann@acme.dev", team_id: team.id),
          SugarSpec::User::CreateChangeset.new(email: "bo@acme.dev", team_id: team.id + 1000),
        ])
      end
      error.on?("sugar_users", "team_id").should be_true
      SugarSpec::User.query.count.should eq(0)
    end
  end

  it "preloads has_many, belongs_to and has_one with one query per association" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      beta = SugarSpec::Team.create!(name: "Beta")
      solo = SugarSpec::Team.create!(name: "Solo")
      SugarSpec::User.create!(email: "ann@acme.dev", team_id: acme.id)
      bob = SugarSpec::User.create!(email: "bob@acme.dev", team_id: acme.id)
      cy = SugarSpec::User.create!(email: "cy@beta.dev", team_id: beta.id)
      ownership = SugarSpec::Team::DefaultChangeset.new(acme, owner_id: bob.id)
      SugarORM::Repo.update(ownership)
      profile = "INSERT INTO sugar_profiles (bio, team_id) VALUES ($1, $2)"
      SugarORM.sql_exec(profile, "Acme bio", acme.id)

      loaded = [] of SugarORM::Loaded(SugarSpec::Team, SugarSpec::Preloads)
      SugarSpec.statements do
        query = SugarSpec::Team.query.order_by(:name)
        loaded = query.preload(:users).preload(:owner).preload(:profile).to_a
      end.should eq(4)
      loaded.map(&.name).should eq(["Acme", "Beta", "Solo"])
      emails = [["ann@acme.dev", "bob@acme.dev"], ["cy@beta.dev"], [] of String]
      loaded.map(&.users.map(&.email)).should eq(emails)
      loaded.map(&.owner.try(&.email)).should eq(["bob@acme.dev", nil, nil])
      loaded.map(&.profile.try(&.bio)).should eq(["Acme bio", nil, nil])
      loaded.first.record.should eq(SugarSpec::Team.query.find!(acme.id))

      teams = [] of SugarSpec::Team
      SugarSpec.statements do
        users = SugarSpec::User.query.order_by(:email).preload(:team)
        users.each { |user| teams << user.team }
      end.should eq(2)
      teams.map(&.name).should eq(["Acme", "Acme", "Beta"])

      found = SugarSpec::Team.query.preload(:users).find!(beta.id)
      found.users.map(&.id).should eq([cy.id])
      SugarSpec::Team.query.preload(:users).find(solo.id + 1000).should be_nil
    end
  end

  it "preloads only the children a query keeps, in its order, in one statement" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      beta = SugarSpec::Team.create!(name: "Beta")
      SugarSpec::User.create!(email: "ann@acme.dev", team_id: acme.id)
      SugarSpec::User.create!(email: "bob@acme.dev", team_id: acme.id)
      SugarSpec::User.create!(email: "cy@acme.dev", team_id: acme.id)
      SugarSpec::User.create!(email: "di@beta.dev", team_id: beta.id)
      %w[Acme-old Acme-new].each { |bio| SugarSpec::Profile.create!(bio: bio, team_id: acme.id) }
      picked = SugarSpec::User.query.where("email LIKE ?", "%acme%")
        .where(email: not("cy@acme.dev")).order_by(:email, :desc)
      latest = SugarSpec::Profile.query.order_by(:id, :desc)
      teams = SugarSpec::Team.query.order_by(:name)
      loaded = [] of SugarORM::Loaded(SugarSpec::Team, SugarSpec::ScopedPreloads)
      SugarSpec.statements do
        loaded = teams.where("seats > ?", 0).preload(:users, picked).preload(:profile, latest).to_a
      end.should eq(3)
      loaded.map(&.users.map(&.email)).should eq([["bob@acme.dev", "ann@acme.dev"], [] of String])
      loaded.map(&.profile.try(&.bio)).should eq(["Acme-new", nil])
      everyone = teams.preload(:users, SugarSpec::User.query.order_by(:email, :desc))
      everyone.find!(acme.id).users.map(&.email)
        .should eq(["cy@acme.dev", "bob@acme.dev", "ann@acme.dev"])
      older = SugarSpec::Profile.query.where(bio: "Acme-old").order_by(:id, :desc)
      teams.preload(:profile, older).to_a.map(&.profile.try(&.bio)).should eq(["Acme-old", nil])
      none = SugarSpec::Profile.query.where(bio: "Acme-lost")
      teams.preload(:profile, none).to_a.map(&.profile).should eq([nil, nil])
    end
  end

  it "preloads has_many children by primary key regardless of insertion order" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      acme = SugarSpec::Team.create!(name: "Acme")
      insert = "INSERT INTO sugar_users (id, email, team_id) " \
               "OVERRIDING SYSTEM VALUE VALUES ($1, $2, $3)"
      [30_i64, 10_i64, 20_i64].each do |id|
        owner.exec(insert, id, "user#{id}@acme.dev", acme.id)
      end
      owner.exec("UPDATE sugar_users SET score = 1.0 WHERE id = 10")

      loaded = SugarSpec::Team.query.preload(:users).find!(acme.id)
      loaded.users.map(&.id).should eq([10_i64, 20_i64, 30_i64])
    end
  end

  it "filters with scopes, Array, Range and nil conditions, and orders results" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      small = SugarSpec::Team.create!(name: "Small", seats: 2)
      medium = SugarSpec::Team.create!(name: "Medium", seats: 5, billing_email: "m@x.dev")
      large = SugarSpec::Team.create!(name: "Large", seats: 9)
      archived = SugarSpec::Team.create!(name: "Archived", seats: 20, archived: true)

      teams = SugarSpec::Team.query
      larger = teams.active.larger_than(3).order_by(:seats, :desc)
      active = SugarSpec::Team::Query.active.order_by(:name)
      names(larger).should eq(["Large", "Medium"])
      names(active).should eq(["Large", "Medium", "Small"])
      ids = teams.where(id: [small.id, large.id]).order_by(:id).to_a.map(&.id)
      ids.should eq([small.id, large.id])
      teams.where(id: [] of Int64).to_a.should be_empty
      names(teams.where(seats: 2..5).order_by(:seats)).should eq(["Small", "Medium"])
      names(teams.where(seats: 2...5)).should eq(["Small"])
      names(teams.where(seats: 9..).order_by(:seats)).should eq(["Large", "Archived"])
      teams.where(billing_email: nil).count.should eq(3)
      teams.where(billing_email: "m@x.dev").first!.id.should eq(medium.id)
      teams.where(created_at: Time.utc(2000, 1, 1)..).count.should eq(4)

      teams.first.try(&.id).should eq(small.id)
      teams.order_by(:seats, :desc).first.try(&.id).should eq(archived.id)
      names(teams.order_by(:seats).limit(2).offset(1)).should eq(["Medium", "Large"])
      teams.order_by(:seats).limit(2).count.should eq(2)
      teams.where(name: "Nobody").exists?.should be_false
      teams.active.exists?.should be_true
      expect_raises(SugarORM::NotFound) { teams.where(name: "Nobody").first! }
      expect_raises(SugarORM::NotFound) { teams.find!(archived.id + 1000) }
      teams.active.find(archived.id).should be_nil

      teams.where(archived: true).delete_all.should eq(1)
      teams.order_by(:seats, :desc).limit(1).delete_all.should eq(1)
      names(teams.order_by(:seats)).should eq(["Small", "Medium"])
    end
  end

  it "sums and groups as exact text, and narrows through a parent query" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      first = SugarSpec::Team.create!(name: "First", seats: 3)
      second = SugarSpec::Team.create!(name: "Second", seats: 4)
      archived = SugarSpec::Team.create!(name: "Archived", seats: 5, archived: true)
      ann = SugarSpec::User.create!(email: "ann@first.dev", team_id: first.id)
      SugarSpec::User.create!(email: "bob@second.dev", team_id: second.id)
      cy = SugarSpec::User.create!(email: "cy@archived.dev", team_id: archived.id)
      owner.exec("UPDATE sugar_users SET score = 1.5 WHERE id = $1", ann.id)
      owner.exec("UPDATE sugar_users SET score = 2.25 WHERE id = $1", cy.id)

      teams = SugarSpec::Team.query
      teams.where(archived: false).sum_text(:seats).should eq("7")
      teams.where(name: "none").sum_text(:seats).should eq("0")
      teams.order_by(:seats).limit(2).sum_text(:seats).should eq("7")
      teams.group_sum_text(:archived, :seats).should eq([{"false", "7"}, {"true", "5"}])
      active = SugarSpec::User.query.where(team: teams.where(archived: false))
      active.sum_text(:score).should eq("1.5")
    end
  end

  it "maps a partial unique index's violation to the field, and allows rows outside it" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarSpec::Login.create!(email: "ann@acme.dev")
      taken = SugarSpec::Login.create(email: "ann@acme.dev")
      taken.errors.should eq({"email" => ["has already been taken"]})
      SugarSpec::Login.create!(email: "ann@acme.dev", deleted_at: Time.utc)
      SugarSpec::Login.create!(email: "ann@acme.dev", deleted_at: Time.utc)
      SugarSpec::Login.query.count.should eq(3)
    end
  end

  it "maps a foreign-key violation to ForeignKeyViolation, naming its constraint" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      SugarSpec::User.create!(email: "ann@acme.dev", team_id: team.id)
      error = expect_raises(SugarORM::ForeignKeyViolation) do
        SugarSpec::Team.query.where(id: team.id).delete_all
      end
      error.constraint.should eq("sugar_users_team_id_fkey")
      error.cause.should be_a(PQ::PQError)
    end
  end

  it "maps a deadlock to DeadlockDetected, and retries it only when asked to" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      a = SugarSpec::Team.create!(name: "A")
      b = SugarSpec::Team.create!(name: "B")
      plain = SugarSpec.cross_update(a.id, b.id, 0)
      plain.map(&.[0].class).sort_by!(&.name).should eq([Nil, SugarORM::DeadlockDetected])
      plain.map(&.[1]).should eq([1, 1])

      retried = SugarSpec.cross_update(a.id, b.id, 1)
      retried.map(&.[0]).should eq([nil, nil])
      retried.map(&.[1]).sort!.should eq([1, 2])
      SugarSpec::Team.query.where(seats: 7).count.should eq(2)
    end
  end

  it "gives up when a conflict outlasts its retries, and re-raises the last one" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      attempts = 0
      expect_raises(SugarORM::SerializationFailure) do
        SugarORM::Repo.transaction(retries: 2) do
          attempts += 1
          raise SugarORM::SerializationFailure.new("could not serialize")
        end
      end
      attempts.should eq(3)
    end
  end

  it "refuses retries inside a transaction, and a negative number" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarORM::Repo.transaction do
        message = "Repo.transaction(retries:) runs only outside a transaction: " \
                  "a savepoint cannot retry what its transaction already did"
        expect_raises(ArgumentError, message) { SugarORM::Repo.transaction(retries: 1) { } }
        SugarORM::Repo.transaction(retries: 0) { }
      end
      expect_raises(ArgumentError, "retries must not be negative") do
        SugarORM::Repo.transaction(retries: -1) { }
      end
    end
  end

  it "preloads the lowest-keyed has_one child with one row per owner" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      beta = SugarSpec::Team.create!(name: "Beta")
      profile = "INSERT INTO sugar_profiles (bio, team_id) VALUES ($1, $2)"
      SugarORM.sql_exec(profile, "first", acme.id)
      SugarORM.sql_exec(profile, "second", acme.id)
      SugarORM.sql_exec(profile, "only", beta.id)

      loaded = [] of SugarORM::Loaded(SugarSpec::Team, NamedTuple(profile: SugarSpec::Profile?))
      SugarSpec.statements do
        loaded = SugarSpec::Team.query.order_by(:name).preload(:profile).to_a
      end.should eq(2)
      loaded.map(&.profile.try(&.bio)).should eq(["first", "only"])

      keys = [] of Int64
      SugarORM::Associations.first_children(
        SugarSpec::Team, SugarSpec::Profile, Int64, "team_id", [acme, beta]
      ) { |key, _| keys << key }
      keys.sort!.should eq([acme.id, beta.id])
    end
  end

  it "takes the min, max and average of a column as exact text, nil when no row has one" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarSpec::Team.create!(name: "Small", seats: 2)
      SugarSpec::Team.create!(name: "Medium", seats: 4)
      SugarSpec::Team.create!(name: "Large", seats: 9, archived: true)

      teams = SugarSpec::Team.query
      teams.min_text(:seats).should eq("2")
      teams.max_text(:seats).should eq("9")
      teams.avg_text(:seats).not_nil!.should start_with("5")
      teams.order_by(:seats).limit(2).max_text(:seats).should eq("4")
      none = teams.where(name: "Nobody")
      bounds = {none.min_text(:seats), none.max_text(:seats), none.avg_text(:seats)}
      bounds.should eq({nil, nil, nil})
      teams.where(billing_email: nil).min_text(:billing_email).should be_nil
      teams.group_count(:archived).should eq([{"false", 2_i64}, {"true", 1_i64}])
      expect_raises(ArgumentError, "group_count orders by its key") do
        teams.order_by(:seats).group_count(:archived)
      end
      expect_raises(ArgumentError, "group_count groups every matching row") do
        teams.limit(1).group_count(:archived)
      end
    end
  end

  it "joins a belongs_to parent, filters and orders by it, and numbers its binds" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      first = SugarSpec::Team.create!(name: "First")
      second = SugarSpec::Team.create!(name: "Second")
      archived = SugarSpec::Team.create!(name: "Archived", archived: true)
      ann = SugarSpec::User.create!(email: "ann@first.dev", team_id: first.id)
      SugarSpec::User.create!(email: "bob@second.dev", team_id: second.id)
      SugarSpec::User.create!(email: "cy@archived.dev", team_id: archived.id)
      owner.exec("UPDATE sugar_users SET score = 1.5 WHERE id = $1", ann.id)

      users = SugarSpec::User.query
      active = SugarSpec::Team.query.where(archived: false)
      joined = users.joins(:team, active).order_by_joined(:team, :name, :desc)
      joined.to_a.map(&.email).should eq(["bob@second.dev", "ann@first.dev"])
      users.joins(:team, active).count.should eq(2)
      users.joins(:team).count.should eq(3)
      scored = users.joins(:team, active).where("score > ?", 1.0).order_by(:id)
      scored.to_a.map(&.email).should eq(["ann@first.dev"])
      scored.to_sql.should contain("INNER JOIN (SELECT \"id\" AS \"sugar_team__id\", ")
      scored.to_sql.should contain(%("archived" = $1))
      scored.to_sql.should contain("score > $2")
      scored.binds.should eq([false, 1.0])

      expect_raises(ArgumentError, "joins(:team) is given twice; pass one parent query") do
        users.joins(:team).joins(:team, active)
      end
      expect_raises(ArgumentError, "order_by_joined(:team, …) needs joins(:team) first") do
        users.order_by_joined(:team, :name)
      end
      expect_raises(ArgumentError, "delete_all deletes from one table") do
        users.joins(:team).delete_all
      end
      expect_raises(ArgumentError, "where takes a parent query without joins") do
        SugarSpec::Team.query.where(owner: users.joins(:team))
      end
      SugarORM::Repo.transaction do
        expect_raises(ArgumentError, "a query with joins does not lock rows") do
          users.joins(:team).lock.to_a
        end
      end
    end
  end

  it "reads every row in batches of a given size, in primary-key order" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      emails = (1..5).map { |number| "user#{number}@acme.dev" }
      emails.each { |email| SugarSpec::User.create!(email: email, team_id: team.id) }

      sizes = [] of Int32
      seen = [] of String
      statements = SugarSpec.statements do
        SugarSpec::User.query.each_batch(2) do |batch|
          sizes << batch.size
          seen.concat(batch.map(&.email))
        end
      end
      sizes.should eq([2, 2, 1])
      seen.should eq(emails)
      statements.should eq(3)

      sizes.clear
      first_four = SugarSpec::User.query.where(email: emails.first(4))
      first_four.each_batch(2) { |batch| sizes << batch.size }
      sizes.should eq([2, 2])
      loaded = [] of Int32
      SugarSpec::User.query.preload(:team).each_batch(3) do |batch|
        loaded << batch.count { |user| user.team.name == "Acme" }
      end
      loaded.should eq([3, 2])
    end
  end

  it "pages by primary key, ascending and descending, with a cursor" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      emails = (1..5).map { |number| "user#{number}@acme.dev" }
      emails.each { |email| SugarSpec::User.create!(email: email, team_id: team.id) }

      users = SugarSpec::User.query
      first = users.page(2)
      second = users.page(2, after: first.after)
      third = users.page(2, after: second.after)
      pages = [first, second, third].map(&.records.map(&.email))
      pages.should eq([emails[0, 2], emails[2, 2], emails[4, 1]])
      third.after.should be_nil
      first.after.should eq(first.records.last.id)

      newest = users.page(3, direction: :desc)
      newest.records.map(&.email).should eq(emails.reverse.first(3))
      users.page(3, after: newest.after, direction: :desc).records.map(&.email)
        .should eq(emails.reverse.last(2))
      users.page(5).after.should be_nil
    end
  end

  it "pages by another field, then the key, through ties and in both directions" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      empty = SugarSpec::User.query.page(2, by: :created_at)
      empty.records.should be_empty
      empty.after.should be_nil
      team = SugarSpec::Team.create!(name: "Acme")
      users = %w[d b a e c].map do |name|
        SugarSpec::User.create!(email: "#{name}@acme.dev", team_id: team.id)
      end
      # Two rows share each created_at, so only the key orders them.
      stamps = ["2026-01-03", "2026-01-01", "2026-01-03", "2026-01-02", "2026-01-01"]
      users.zip(stamps) do |user, stamp|
        SugarORM.sql_exec("UPDATE sugar_users SET created_at = $1 WHERE id = $2",
          Time.parse_utc(stamp, "%F"), user.id)
      end
      query = SugarSpec::User.query
      newest_first = [users[2], users[0], users[3], users[4], users[1]].map(&.email)
      pages = [] of Array(String)
      after = nil.as({Time, Int64}?)
      loop do
        page = query.page(2, by: :created_at, after: after, direction: :desc)
        pages << page.records.map(&.email)
        break unless after = page.after
        after.should eq({page.records.last.created_at, page.records.last.id})
      end
      pages.should eq([newest_first[0, 2], newest_first[2, 2], newest_first[4, 1]])

      first = query.page(3, by: :email)
      first.records.map(&.email).should eq(%w[a b c].map { |name| "#{name}@acme.dev" })
      query.page(3, by: :email, after: first.after).records.map(&.email)
        .should eq(%w[d e].map { |name| "#{name}@acme.dev" })
      query.where(email: starting_with("d")).page(3, by: :email).records.size.should eq(1)
      query.page(5, by: :email).after.should be_nil
    end
  end

  it "pages by a field through preloads, joins, a deleted cursor row and a Time in a URL" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      users = %w[a b c d e].map do |name|
        SugarSpec::User.create!(email: "#{name}@acme.dev", team_id: team.id)
      end
      users.each { |user| SugarSpec::Note.create!(body: "by #{user.email}", user_id: user.id) }
      emails = users.map(&.email)

      preloaded = SugarSpec::User.query.preload(:notes).page(2, by: :email)
      preloaded.records.map { |user| user.notes.map(&.body) }
        .should eq([["by a@acme.dev"], ["by b@acme.dev"]])
      preloaded.after.should eq({"b@acme.dev", users[1].id})

      # Both tables have id, created_at and updated_at; the page names its own table's.
      joined = SugarSpec::User.query.joins(:team, SugarSpec::Team.query.where(name: "Acme"))
      joined.page(3, by: :created_at, direction: :desc).records.map(&.email)
        .should eq(emails.reverse.first(3))

      # The cursor names a position, not a row, so deleting its row skips nothing.
      first = SugarSpec::User.query.page(2, by: :email)
      SugarSpec::Note.query.where(user_id: users[1].id).delete_all
      users[1].delete.should be_true
      SugarSpec::User.query.page(2, by: :email, after: first.after).records.map(&.email)
        .should eq(emails[2, 2])

      # PostgreSQL keeps microseconds; a cursor written to a URL keeps all six digits.
      stamp = Time.utc(2026, 5, 1, 12, 0, 0, nanosecond: 123_456_000)
      users[2..].each_with_index do |user, index|
        SugarORM.sql_exec("UPDATE sugar_users SET created_at = $1 WHERE id = $2",
          stamp + (index * 100).microseconds, user.id)
      end
      page = SugarSpec::User.query.page(1, by: :created_at)
      time, id = page.after.not_nil!
      param = time.to_rfc3339(fraction_digits: 6)
      param.should eq("2026-05-01T12:00:00.123456Z")
      from_url = {Time.parse_rfc3339(param), id}
      SugarSpec::User.query.page(1, by: :created_at, after: from_url).records.map(&.email)
        .should eq([emails[3]])
      seconds = {Time.parse_rfc3339(time.to_rfc3339), id}
      SugarSpec::User.query.page(1, by: :created_at, after: seconds).records.map(&.email)
        .should eq([emails[2]])
    end
  end

  it "pages back with before:, by the key and by a field, keeping the page's order" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      users = %w[e d c b a].map do |name|
        SugarSpec::User.create!(email: "#{name}@acme.dev", team_id: team.id)
      end
      query = SugarSpec::User.query

      first = query.page(2)
      first.earlier?.should be_false
      second = query.page(2, after: first.after)
      second.map(&.email).should eq(%w[c@acme.dev b@acme.dev])
      second.before.should eq(users[2].id)
      back = query.page(2, before: second.before)
      back.map(&.email).should eq(first.map(&.email))
      back.before.should be_nil
      back.after.should eq(users[1].id)
      query.page(2, before: users[4].id).map(&.email).should eq(%w[c@acme.dev b@acme.dev])
      query.page(2, before: users[4].id).before.should eq(users[2].id)

      # A page by a field in descending order pages back the same way.
      by_email = query.page(2, by: :email, direction: :desc)
      by_email.map(&.email).should eq(%w[e@acme.dev d@acme.dev])
      next_page = query.page(2, by: :email, after: by_email.after, direction: :desc)
      next_page.map(&.email).should eq(%w[c@acme.dev b@acme.dev])
      next_page.before_params.should eq({"before"     => "c@acme.dev",
                                         "before_key" => users[2].id.to_s})
      previous = query.page(2, by: :email, before: next_page.before, direction: :desc)
      previous.map(&.email).should eq(%w[e@acme.dev d@acme.dev])
      previous.earlier?.should be_false
      previous.after_params.should eq({"after" => "d@acme.dev", "after_key" => users[1].id.to_s})
      query.page(2, by: :email, after: next_page.after, direction: :desc).more?.should be_false
    end
  end

  it "pages by an orderable codec field, comparing stored values" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      days = ["2026-03-10", "2026-01-31", "2026-03-10", "2025-12-01"]
      rows = days.map do |day|
        SugarSpec::Deadline.create!(due_on: SugarORM::Date.parse(day))
      end
      first = SugarSpec::Deadline.query.page(2, by: :due_on)
      first.records.map(&.id).should eq([rows[3].id, rows[1].id])
      first.after.should eq({SugarORM::Date.parse("2026-01-31"), rows[1].id})
      rest = SugarSpec::Deadline.query.page(2, by: :due_on, after: first.after)
      rest.records.map(&.id).should eq([rows[0].id, rows[2].id])
      rest.after.should be_nil
    end
  end

  it "refuses batches and pages of a query that orders, limits or locks, and bad sizes" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      users = SugarSpec::User.query
      ordered = "orders by the primary key and sets its own limit; " \
                "remove order_by, limit and offset from this query"
      expect_raises(ArgumentError, "each_batch #{ordered}") do
        users.order_by(:email).each_batch { }
      end
      expect_raises(ArgumentError, "page #{ordered}") { users.limit(1).page(2) }
      expect_raises(ArgumentError, "page #{ordered}") { users.offset(1).page(2) }
      expect_raises(ArgumentError, "each_batch takes a size of at least 1") do
        users.each_batch(0) { }
      end
      expect_raises(ArgumentError, "page takes a size of at least 1") { users.page(0) }
      expect_raises(ArgumentError, "page direction must be :asc or :desc, not :sideways") do
        users.page(2, direction: :sideways)
      end
      message = "each_batch reads in several statements; remove .lock from this query"
      expect_raises(ArgumentError, message) { users.lock.each_batch { } }
    end
  end

  it "nests transactions with savepoints and binds a connection to the fiber" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner, runtime|
      SugarORM::Repo.transaction do
        SugarSpec::Team.create!(name: "Outer")
        SugarORM::Repo.transaction do
          SugarSpec::Team.create!(name: "Inner")
          SugarORM::Repo.rollback
        end
        SugarORM::Repo.transaction { SugarSpec::Team.create!(name: "Kept inner") }
        owner.query_one("SELECT count(*) FROM sugar_teams", as: Int64).should eq(0)
      end
      SugarSpec::Team.query.order_by(:name).to_a.map(&.name).should eq(["Kept inner", "Outer"])

      expect_raises(Exception, "boom") do
        SugarORM::Repo.transaction do
          SugarSpec::Team.create!(name: "Doomed")
          raise "boom"
        end
      end
      SugarSpec::Team.query.where(name: "Doomed").exists?.should be_false

      SugarORM::Repo.transaction do
        taken = SugarSpec::Team.create(name: "Outer")
        taken.errors.should eq({"name" => ["has already been taken"]})
        SugarSpec::Team.create!(name: "After a mapped violation")
      end
      SugarSpec::Team.query.where(name: "After a mapped violation").exists?.should be_true

      runtime.using_connection do |connection|
        connection.transaction do |transaction|
          SugarORM::Repo.bind(connection) do
            SugarSpec::Team.create!(name: "Uncommitted")
            SugarSpec::Team.query.where(name: "Uncommitted").count.should eq(1)
            count = "SELECT count(*) AS total FROM sugar_teams WHERE name = $1"
            totals = SugarORM.sql(count, "Uncommitted", as: {total: Int64})
            totals.should eq([{total: 1_i64}])
            SugarORM::Repo.connection(&.same?(connection)).should be_true
          end
          SugarORM::Repo.bind(transaction) do
            SugarORM::Repo.transaction do
              SugarSpec::Team.create!(name: "Savepoint")
              SugarORM::Repo.rollback
            end
            SugarSpec::Team.query.where(name: "Savepoint").exists?.should be_false
          end
          uncommitted = "SELECT count(*) FROM sugar_teams WHERE name = 'Uncommitted'"
          owner.query_one(uncommitted, as: Int64).should eq(0)
          transaction.rollback
        end
      end
      SugarSpec::Team.query.where(name: "Uncommitted").exists?.should be_false
    end
  end

  it "returns the connections it checks out to the pool, and never a bound one" do
    SugarSpec.with_tables(owner_url, runtime_url) do |_, runtime|
      checked_out = -> { runtime.pool.stats.open_connections - runtime.pool.stats.idle_connections }
      SugarORM::Repo.exec("SELECT 1")
      SugarSpec::Team.create!(name: "Pooled")
      SugarSpec::Team.query.count(runtime).should eq(1)
      checked_out.call.should eq(0)

      held = runtime.checkout
      begin
        SugarORM::Repo.bind(held) { SugarSpec::Team.create!(name: "Bound") }
        SugarSpec::Team.query.count(held).should eq(2)
        checked_out.call.should eq(1)
      ensure
        held.release
      end
      checked_out.call.should eq(0)
    end
  end

  it "reads typed rows from CTEs, window functions and RETURNING, and checks the column shape" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      beta = SugarSpec::Team.create!(name: "Beta")
      members = {"ann@acme.dev" => acme, "bob@acme.dev" => acme, "cy@beta.dev" => beta}
      members.each do |email, team|
        SugarSpec::User.create!(email: email, team_id: team.id)
      end

      totals = SugarORM.sql(<<-SQL, as: {team_id: Int64, total: Int64})
        WITH counts AS (SELECT team_id, count(*) AS total FROM sugar_users GROUP BY team_id)
        SELECT team_id, total FROM counts ORDER BY team_id
        SQL
      totals.should eq([{team_id: acme.id, total: 2_i64}, {team_id: beta.id, total: 1_i64}])

      rank = "SELECT email, " \
             "rank() OVER (PARTITION BY team_id ORDER BY email DESC) AS position " \
             "FROM sugar_users ORDER BY email"
      ranked = SugarORM.sql(rank, as: {email: String, position: Int64})
      ranked.should eq([
        {email: "ann@acme.dev", position: 2_i64},
        {email: "bob@acme.dev", position: 1_i64},
        {email: "cy@beta.dev", position: 1_i64},
      ])

      grow = "UPDATE sugar_teams SET seats = seats + $1 WHERE name = $2 " \
             "RETURNING id, seats"
      returned = SugarORM.sql(grow, 4, "Acme", as: {id: Int64, seats: Int32})
      returned.should eq([{id: acme.id, seats: 9}])
      archive = "UPDATE sugar_teams SET archived = true WHERE seats < $1"
      SugarORM.sql_exec(archive, 9).should eq(1)

      shape = {id: Int64, name: String}
      error = expect_raises(SugarORM::ShapeError) do
        SugarORM.sql("SELECT id, name AS title FROM sugar_teams", as: shape)
      end
      mismatch = "expected columns (id, name) but the query returned (id, title)"
      error.message.not_nil!.should contain(mismatch)
      expect_raises(SugarORM::ShapeError) do
        SugarORM.sql("SELECT id FROM sugar_teams", as: shape)
      end
    end
  end

  it "finds the rows whose jsonb document contains another, through its GIN index" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      late = {"state" => "late", "by" => "ann"}
      rows = [
        SugarSpec::Snapshot.new("first", [late]),
        SugarSpec::Snapshot.new("second", [{"state" => "paid"}]),
        SugarSpec::Snapshot.new("third", [{"state" => "late", "by" => "bo"}, {"state" => "paid"}]),
      ].map do |snapshot|
        SugarSpec::Quote.create!(rate: SugarSpec::Rate.new("1"), snapshot: snapshot)
      end
      quotes = SugarSpec::Quote.query
      found = quotes.where(snapshot: containing({history: [{state: "late"}]})).order_by(:id)
      found.to_a.map(&.id).should eq([rows[0].id, rows[2].id])
      quotes.where(snapshot: containing({history: [late]})).to_a.map(&.id)
        .should eq([rows[0].id])
      quotes.where(snapshot: containing({label: "second"})).count.should eq(1)
      quotes.where(snapshot: containing({label: "fourth"})).count.should eq(0)
      quotes.where(snapshot: containing(JSON.parse(%({"history": []})))).count.should eq(3)

      # A NULL document contains nothing, not even an empty object.
      rows[0].update!(notes: JSON.parse(%({"flag": true})))
      quotes.where(notes: containing({flag: true})).to_a.map(&.id).should eq([rows[0].id])
      quotes.where(notes: containing(Hash(String, String).new)).count.should eq(1)
      quotes.where(notes: nil).count.should eq(2)
      # not keeps the rows whose document is NULL, unless unknown: :drop.
      quotes.where(notes: not(containing({flag: true}))).count.should eq(2)
      quotes.where(notes: not(containing({flag: true}), unknown: :drop)).count.should eq(0)
      quotes.where(snapshot: not(containing({history: [{state: "late"}]}))).to_a.map(&.id)
        .should eq([rows[1].id])

      # A joined parent's columns are renamed inside its subquery, so meta names one column.
      ledger = SugarSpec::Ledger.create!(meta: JSON.parse(%({"kind": "refund"})))
      SugarSpec::Entry.create!(ledger_id: ledger.id, meta: JSON.parse(%({"kind": "sale"})))
      joined = SugarSpec::Entry.query.joins(:ledger, SugarSpec::Ledger.query)
      joined.where(meta: containing({kind: "sale"})).count.should eq(1)
      joined.where(meta: containing({kind: "refund"})).count.should eq(0)

      SugarORM::Repo.transaction do
        SugarORM.sql_exec("SET LOCAL enable_seqscan = off")
        plan = SugarORM::Repo.query_all("EXPLAIN #{found.to_sql}", found.binds, &.read(String))
        plan.join("\n").should contain("Bitmap Index Scan on index_sugar_quotes_on_snapshot")
      end
    end
  end

  it "stores a type through a codec without a float round trip, in numeric and jsonb columns" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      exact = "12345678901234567890.1234567890"
      history = [{"price" => "98765432109876543210.0123456789"}]
      snapshot = SugarSpec::Snapshot.new("first", history)
      quote = SugarSpec::Quote.create!(
        rate: SugarSpec::Rate.new(exact), snapshot: snapshot
      )
      quote.rate.text.should eq(exact)
      quote.fee.should be_nil
      quote.snapshot.should eq(snapshot)

      found = SugarSpec::Quote.query.find!(quote.id)
      found.rate.should eq(SugarSpec::Rate.new(exact))
      found.fee.should be_nil
      found.snapshot.history.should eq(history)

      matches = SugarSpec::Quote.query.where(rate: SugarSpec::Rate.new(exact)).to_a
      matches.map(&.id).should eq([quote.id])
      SugarSpec::Quote.query.where(fee: nil).to_a.size.should eq(1)
      SugarSpec::Quote.query.where(fee: SugarSpec::Rate.new("1.0")).to_a.should be_empty

      same = found.update(rate: SugarSpec::Rate.new(exact))
      same.saved?.should be_true
      same.changes.should be_empty

      changed = found.update!(fee: SugarSpec::Rate.new("0.0000000001"))
      changed.fee.should eq(SugarSpec::Rate.new("0.0000000001"))
      changed.update!(fee: nil).fee.should be_nil

      rows = SugarORM.sql(
        "SELECT rate::text AS rate FROM sugar_quotes", as: {rate: String}
      )
      rows.should eq([{rate: exact}])
    end
  end

  it "stores a calendar day in a date column and reads it back as the same day" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      day = SugarORM::Date.new(2026, 10, 24)
      deadline = SugarSpec::Deadline.create!(due_on: day)
      deadline.due_on.should eq(day)
      deadline.done_on.should be_nil

      found = SugarSpec::Deadline.query.find!(deadline.id)
      found.due_on.should eq(day)
      SugarSpec::Deadline.query.where(due_on: day).to_a.map(&.id).should eq([deadline.id])
      next_day = SugarORM::Date.new(2026, 10, 25)
      SugarSpec::Deadline.query.where(due_on: next_day).to_a.should be_empty
      SugarSpec::Deadline.query.where(done_on: nil).to_a.size.should eq(1)

      finished = found.update!(done_on: day.plus_days(2))
      finished.done_on.should eq(SugarORM::Date.new(2026, 10, 26))
      SugarSpec::Deadline.query.find!(deadline.id).done_on.should eq(finished.done_on)
      finished.update!(done_on: nil).done_on.should be_nil

      edges = [SugarORM::Date.new(1, 1, 1), SugarORM::Date.new(2024, 2, 29),
               SugarORM::Date.new(9999, 12, 31)]
      edges.each do |edge|
        SugarSpec::Deadline.create!(due_on: edge)
        SugarSpec::Deadline.query.where(due_on: edge).first!.due_on.should eq(edge)
      end

      shape = {due: String, same: Bool, type: String}
      rows = SugarORM.sql(<<-SQL, as: shape)
        SELECT due_on::text AS due, due_on = DATE '2026-10-24' AS same,
               pg_typeof(due_on)::text AS type
        FROM sugar_deadlines WHERE id = #{deadline.id}
        SQL
      rows.should eq([{due: "2026-10-24", same: true, type: "date"}])
    end
  end

  it "stores an enum member as its snake_case word in text, behind a check listing the words" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      parcel = SugarSpec::Parcel.create!(status: SugarSpec::ParcelStatus::OnHold)
      parcel.status.should eq(SugarSpec::ParcelStatus::OnHold)
      parcel.returned_as.should be_nil
      SugarSpec::Parcel.create!(status: :shipped)
      dispatched = SugarSpec::Parcel::Dispatch.new(status: :pending)
      SugarORM::Repo.insert(dispatched).errors.should eq({"status" => ["is invalid"]})

      held = SugarSpec::Parcel.query.where(status: SugarSpec::ParcelStatus::OnHold)
      held.to_a.map(&.id).should eq([parcel.id])
      SugarSpec::Parcel.query.where(returned_as: nil).to_a.size.should eq(2)
      returned = parcel.update!(returned_as: SugarSpec::ParcelStatus::Pending)
      SugarSpec::Parcel.query.find!(parcel.id).returned_as.should eq(returned.returned_as)

      shape = {status: String, returned_as: String?, type: String}
      rows = SugarORM.sql(<<-SQL, as: shape)
        SELECT status, returned_as, pg_typeof(status)::text AS type FROM sugar_parcels ORDER BY id
        SQL
      rows.should eq([
        {status: "on_hold", returned_as: "waiting", type: "text"},
        {status: "shipped", returned_as: nil, type: "text"},
      ])

      check = SugarSpec::Parcel.__sugar_table.checks.first
      check.name.should match(/\Acheck_sugar_parcels_status_\d+\z/)
      check.expression.should eq(%("status" IN ('pending', 'shipped', 'on_hold')))
      SugarSpec::Parcel.__sugar_table.checks.size.should eq(2)
      expect_raises(PQ::PQError, check.name) do
        owner.exec("INSERT INTO sugar_parcels (status) VALUES ('OnHold')")
      end
      expect_raises(PQ::PQError, "check_sugar_parcels_returned_as_") do
        owner.exec("INSERT INTO sugar_parcels (status, returned_as) VALUES ('shipped', 'pending')")
      end

      owner.exec("ALTER TABLE sugar_parcels DROP CONSTRAINT #{check.name}")
      owner.exec("INSERT INTO sugar_parcels (status) VALUES ('lost')")
      expect_raises(ArgumentError, %("lost" is not a word of SugarSpec::ParcelStatus in status)) do
        SugarSpec::Parcel.query.to_a
      end
    end
  end

  it "refuses to read a date that is not YYYY-MM-DD, naming the session's DateStyle" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      SugarSpec::Deadline.create!(due_on: SugarORM::Date.new(2026, 10, 24))
      SugarORM::Repo.transaction do
        SugarORM.sql_exec("SET LOCAL datestyle = 'German'")
        error = expect_raises(ArgumentError, "is not a YYYY-MM-DD day") do
          SugarSpec::Deadline.query.to_a
        end
        error.message.not_nil!.should contain("24.10.2026")
        error.message.not_nil!.should contain("DateStyle")
      end
      SugarSpec::Deadline.query.to_a.size.should eq(1)

      owner.exec("INSERT INTO sugar_deadlines (due_on) VALUES ('infinity')")
      expect_raises(ArgumentError, "infinity") { SugarSpec::Deadline.query.to_a }
    end
  end

  it "bounds and orders a date column by day, with a Range in where and order_by" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      day = ->(number : Int32) { SugarORM::Date.new(2026, 10, number) }
      [24, 21, 25, 22, 23].each do |number|
        done = number.odd? ? day.call(number + 1) : nil
        SugarSpec::Deadline.create!(due_on: day.call(number), done_on: done)
      end
      due = ->(query : SugarSpec::Deadline::Query) { query.to_a.map(&.due_on.day) }
      ordered = SugarSpec::Deadline.query.order_by(:due_on)

      due.call(ordered).should eq([21, 22, 23, 24, 25])
      due.call(SugarSpec::Deadline.query.order_by(:due_on, :desc)).should eq([25, 24, 23, 22, 21])
      due.call(ordered.where(due_on: day.call(22)..day.call(24))).should eq([22, 23, 24])
      due.call(ordered.where(due_on: day.call(22)...day.call(24))).should eq([22, 23])
      due.call(ordered.where(due_on: day.call(24)..)).should eq([24, 25])
      due.call(ordered.where(due_on: ..day.call(22))).should eq([21, 22])
      due.call(ordered.where(due_on: ...day.call(22))).should eq([21])
      due.call(ordered.where(due_on: day.call(25)..day.call(21))).should be_empty
      due.call(ordered.where(done_on: day.call(22)..day.call(24))).should eq([21, 23])
      due.call(ordered.where(done_on: nil)).should eq([22, 24])
      both = ordered.where(due_on: day.call(22)..day.call(25), done_on: day.call(24)..)
      due.call(both).should eq([23, 25])

      SugarSpec::Deadline.query.where(due_on: ..day.call(22)).count.should eq(2)
      SugarSpec::Deadline.query.where(due_on: day.call(26)..).exists?.should be_false
      ordered.first!.due_on.should eq(day.call(21))
      SugarSpec::Deadline.query.where(due_on: day.call(25)..).delete_all.should eq(1)
      SugarSpec::Deadline.query.count.should eq(4)
    end
  end

  it "creates a date column the differ finds matching, and adds one to an existing table" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      declared = [SugarSpec::Deadline.__sugar_table]
      snapshot = SugarORM::Introspection.read(owner)
      live = snapshot.tables.find! { |table| table.name == "sugar_deadlines" }
      live.columns.map { |column| {column.name, column.sql_type, column.nullable} }.should eq([
        {"id", "bigint", false}, {"due_on", "date", false}, {"done_on", "date", true},
      ])
      SugarORM::Differ.diff(declared, snapshot).clean?.should be_true

      owner.exec("ALTER TABLE sugar_deadlines DROP COLUMN done_on")
      plan = SugarORM::Differ.diff(declared, SugarORM::Introspection.read(owner))
      plan.halts.should be_empty
      statements = SugarORM::DDL.statements(plan.transactional)
      statements.should eq([%(ALTER TABLE "sugar_deadlines" ADD COLUMN "done_on" date)])
      statements.each { |sql| owner.exec(sql) }
      SugarORM::Differ.diff(declared, SugarORM::Introspection.read(owner)).clean?.should be_true
    end
  end

  it "maps a range check's violation to its field, and an expression check's to on:" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      # reserved: -1 keeps `reserved <= stock`, so only the range check fails.
      below = SugarSpec::Shelf.create(stock: -1, reserved: -1)
      below.saved?.should be_false
      below.errors.should eq({"stock" => ["must be at least 0"]})
      SugarSpec::Shelf.create(stock: 11).errors.should eq({"stock" => ["must be at most 10"]})
      over = SugarSpec::Shelf.create(stock: 2, reserved: 5)
      over.errors.should eq({"reserved" => ["exceeds stock"]})
      SugarSpec::Shelf.query.count.should eq(0)

      SugarORM::Repo.transaction do
        SugarSpec::Shelf.create(stock: -1, reserved: -1).saved?.should be_false
        SugarSpec::Shelf.create!(stock: 3, reserved: 1).stock.should eq(3)
      end
      SugarSpec::Shelf.query.count.should eq(1)
    end
  end

  it "raises CheckViolation for a check no changeset maps, naming its constraint" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      below = SugarSpec::Shelf::DefaultChangeset.new(stock: -1, reserved: -1)
      SugarORM::Repo.insert(below).errors.should eq({"stock" => ["must be at least 0"]})

      unmapped = SugarSpec::Shelf::DefaultChangeset.new(stock: 1, reserved: 2)
      error = expect_raises(SugarORM::CheckViolation) { SugarORM::Repo.insert(unmapped) }
      error.constraint.should eq("check_sugar_shelves_reserved_within_stock")
      error.table.should eq("sugar_shelves")

      raw = "INSERT INTO sugar_shelves (stock, reserved) VALUES (-1, -1)"
      error = expect_raises(SugarORM::CheckViolation) { SugarORM.sql_exec(raw) }
      error.constraint.should eq("check_sugar_shelves_stock")
    end
  end

  it "locks a row with one FOR UPDATE statement inside a transaction" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      SugarORM::Repo.transaction do
        found = [] of SugarSpec::Team
        delta = SugarSpec.statements { found << SugarSpec::Team.query.lock.find!(team.id) }
        delta.should eq(1)
        found.first.name.should eq("Acme")
        SugarSpec::Team.query.where(id: team.id).lock.first!.id.should eq(team.id)
        SugarSpec::Team.query.order_by(:id).lock.to_a.map(&.id).should eq([team.id])
      end
    end
  end

  it "opens a transaction at the isolation level it is given, before the block's first statement" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      level = {level: String}
      show = "SELECT current_setting('transaction_isolation') AS level"
      SugarORM::Repo.transaction { SugarORM.sql(show, as: level).first[:level] }
        .should eq("read committed")
      {repeatable_read: "repeatable read", serializable: "serializable"}.each do |name, shown|
        read = SugarORM::Repo.transaction(isolation: name) do
          SugarORM.sql(show, as: level).first[:level]
        end
        read.should eq(shown)
      end
      SugarSpec.statements do
        SugarORM::Repo.transaction(isolation: :serializable, read_only: true) do
          SugarSpec::Team.query.count
        end
      end.should eq(1)
      expect_raises(ArgumentError, "isolation must be :read_committed, :repeatable_read or " \
                                   ":serializable, not :snapshot") do
        SugarORM::Repo.transaction(isolation: :snapshot) { }
      end
    end
  end

  it "keeps a savepoint at its transaction's level, and refuses another" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarORM::Repo.transaction(isolation: :serializable) do
        SugarORM::Repo.transaction(isolation: :serializable) { SugarSpec::Team.create!(name: "A") }
        message = "Repo.transaction(isolation: :repeatable_read) runs inside a transaction " \
                  "at serializable"
        expect_raises(ArgumentError, message) do
          SugarORM::Repo.transaction(isolation: :repeatable_read) { }
        end
      end
      SugarSpec::Team.query.count.should eq(1)
    end
  end

  it "refuses writes in a read-only transaction, or only in a read-only savepoint" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      expect_raises(PQ::PQError, "cannot execute INSERT in a read-only transaction") do
        SugarORM::Repo.transaction(read_only: true) { SugarSpec::Team.create!(name: "A") }
      end
      SugarORM::Repo.transaction do
        SugarSpec::Team.create!(name: "B")
        expect_raises(PQ::PQError, "cannot execute DELETE in a read-only transaction") do
          SugarORM::Repo.transaction(read_only: true) { SugarSpec::Team.query.delete_all }
        end
        SugarSpec::Team.create!(name: "C")
      end
      SugarSpec::Team.query.order_by(:name).to_a.map(&.name).should eq(["B", "C"])
    end
  end

  it "refuses to lock outside a transaction and to count through a lock" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      statements = SugarSpec.statements do
        expect_raises(SugarORM::Error, /no transaction is open/) do
          SugarSpec::Team.query.lock.find!(team.id)
        end
      end
      statements.should eq(0)
      expect_raises(ArgumentError, /count does not lock rows/) do
        SugarSpec::Team.query.lock.count
      end
    end
  end

  it "makes a competing lock wait, then reads what the first transaction committed" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      team = SugarSpec::Team.create!(name: "Acme")
      seen = [] of Int32
      first = -> { SugarSpec::Team.query.lock.find!(team.id).update!(seats: 9) }
      second = -> { seen << SugarSpec::Team.query.lock.find!(team.id).seats }
      SugarSpec.contend(owner, first, second)
      seen.should eq([9])
    end
  end

  it "makes a competing lock wait, then reads the original row after a rollback" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      team = SugarSpec::Team.create!(name: "Acme")
      seen = [] of Int32
      first = -> { SugarSpec::Team.query.lock.find!(team.id).update!(seats: 9) }
      second = -> { seen << SugarSpec::Team.query.lock.find!(team.id).seats }
      SugarSpec.contend(owner, first, second, rollback: true)
      seen.should eq([5])
    end
  end

  it "updates every matching row in one statement, and sets updated_at" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme", billing_email: "pay@acme.test")
      SugarSpec::Team.create!(name: "Brew", billing_email: "pay@brew.test", archived: true)
      SugarORM.sql_exec("UPDATE sugar_teams SET updated_at = now() - interval '1 day'")
      updated = 0_i64
      statements = SugarSpec.statements do
        updated = SugarSpec::Team.query.where(archived: false)
          .update_all(seats: 9, billing_email: nil)
      end
      updated.should eq(1)
      statements.should eq(1)
      teams = SugarSpec::Team.query.order_by(:name).to_a
      teams.map { |team| {team.seats, team.billing_email} }
        .should eq([{9, nil}, {5, "pay@brew.test"}])
      fresh = SugarSpec::Team.query.where(updated_at: (Time.utc - 1.hour)..).to_a.map(&.id)
      fresh.should eq([acme.id])
      SugarSpec::Team.query.where(name: "None").update_all(seats: 1).should eq(0)
    end
  end

  it "counts the version up in update_all, so a changeset loaded before it is stale" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      stored = SugarSpec::Sale.create!(tea_id: 1_i64, sold: 1)
      SugarSpec::Sale.query.where(id: stored.id).update_all(sold: 4).should eq(1)
      SugarSpec::Sale.query.find!(stored.id).lock_version.should eq(1)
      late = SugarSpec::Sale::Count.new(stored, sold: 2)
      SugarORM::Repo.update(late)
      late.stale?.should be_true
    end
  end

  it "sets codec, enum and date fields in update_all, and a nullable one to nil" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      held = SugarSpec::ParcelStatus::OnHold
      parcel = SugarSpec::Parcel.create!(status: :pending, returned_as: :shipped)
      SugarSpec::Parcel.query.update_all(status: held, returned_as: nil).should eq(1)
      stored = SugarSpec::Parcel.query.find!(parcel.id)
      {stored.status, stored.returned_as}.should eq({held, nil})
      SugarSpec::Parcel.query.update_all(returned_as: :pending).should eq(1)
      words = SugarORM.sql("SELECT status, returned_as FROM sugar_parcels",
        as: {status: String, returned_as: String})
      words.first.should eq({status: "on_hold", returned_as: "waiting"})

      deadline = SugarSpec::Deadline.create!(due_on: SugarORM::Date.new(2026, 12, 1),
        done_on: SugarORM::Date.new(2026, 12, 2))
      later = SugarORM::Date.new(2027, 1, 15)
      SugarSpec::Deadline.query.update_all(due_on: later, done_on: nil).should eq(1)
      moved = SugarSpec::Deadline.query.find!(deadline.id)
      {moved.due_on, moved.done_on}.should eq({later, nil})

      snapshot = SugarSpec::Snapshot.new("first", [] of Hash(String, String))
      quote = SugarSpec::Quote.create!(rate: SugarSpec::Rate.new("1.5000000000"),
        fee: SugarSpec::Rate.new("0.2500000000"), snapshot: snapshot)
      rate = SugarSpec::Rate.new("2.7500000000")
      SugarSpec::Quote.query.update_all(rate: rate, fee: nil).should eq(1)
      repriced = SugarSpec::Quote.query.find!(quote.id)
      {repriced.rate, repriced.fee}.should eq({rate, nil})
    end
  end

  it "refuses update_all with no field, a lock, a limit, an offset, an order or a join" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarSpec::Team.create!(name: "Acme")
      SugarSpec::Team.create!(name: "Brew")
      teams = SugarSpec::Team.query
      expect_raises(ArgumentError, "update_all takes at least one field to set") do
        teams.update_all
      end
      expect_raises(ArgumentError, "update_all does not lock rows") do
        teams.lock.update_all(seats: 1)
      end
      expect_raises(ArgumentError, "update_all updates every matching row; remove limit") do
        teams.limit(1).update_all(seats: 1)
      end
      expect_raises(ArgumentError, "update_all updates every matching row; remove limit") do
        teams.offset(1).update_all(seats: 1)
      end
      expect_raises(ArgumentError, "update_all updates rows in no order; remove order_by") do
        teams.order_by(:name).update_all(seats: 1)
      end
      expect_raises(ArgumentError, "update_all updates one table") do
        SugarSpec::User.query.joins(:team).update_all(email: "x@caramel.dev")
      end
      expect_raises(SugarORM::UniqueViolation) { teams.update_all(name: "Same") }
      teams.order_by(:name).to_a.map(&.name).should eq(["Acme", "Brew"])
    end
  end

  it "keeps the parents that have, or lack, a child a query matches" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      brew = SugarSpec::Team.create!(name: "Brew")
      SugarSpec::Team.create!(name: "Cask")
      SugarSpec::User.create!(email: "ann@acme.test", team_id: acme.id)
      SugarSpec::User.create!(email: "bo@brew.test", team_id: brew.id)
      SugarSpec::Profile.create!(bio: "Roasters", team_id: brew.id)
      teams = SugarSpec::Team.query.order_by(:name)
      names = ->(query : SugarSpec::Team::QueryOf(NamedTuple())) { query.to_a.map(&.name) }
      names.call(teams.where(users: SugarSpec::User.query)).should eq(["Acme", "Brew"])
      names.call(teams.where(users: not(SugarSpec::User.query))).should eq(["Cask"])
      acme_users = SugarSpec::User.query.where(email: "ann@acme.test")
      names.call(teams.where(users: acme_users)).should eq(["Acme"])
      names.call(teams.where(users: not(acme_users), profile: SugarSpec::Profile.query))
        .should eq(["Brew"])
      names.call(teams.where(users: acme_users).rest).should eq(["Brew", "Cask"])
      sql = teams.where(seats: 5, users: acme_users).to_sql
      sql.should contain(%("seats" = $1 AND EXISTS \(SELECT 1 FROM "sugar_users" WHERE ))
      sql.should contain(%("sugar_users"."team_id" = "sugar_teams"."id" AND "email" = $2\)))
      statements = SugarSpec.statements { teams.where(users: acme_users).to_a }
      statements.should eq(1)
    end
  end

  it "nests child queries to any depth, through other schemas and through its own" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      acme = SugarSpec::Team.create!(name: "Acme")
      brew = SugarSpec::Team.create!(name: "Brew")
      ann = SugarSpec::User.create!(email: "ann@acme.test", team_id: acme.id)
      SugarSpec::User.create!(email: "bo@brew.test", team_id: brew.id)
      SugarSpec::Note.create!(body: "Roast on Friday", user_id: ann.id)
      friday = SugarSpec::Note.query.where(body: "Roast on Friday")
      noted = SugarSpec::User.query.where(notes: friday)
      SugarSpec::Team.query.where(users: noted).to_a.map(&.name).should eq(["Acme"])
      silent = SugarSpec::User.query.where(notes: not(SugarSpec::Note.query))
      SugarSpec::Team.query.where(users: silent).to_a.map(&.name).should eq(["Brew"])

      tea = SugarSpec::Category.create!(name: "Tea")
      green = SugarSpec::Category.create!(name: "Green", parent_id: tea.id)
      SugarSpec::Category.create!(name: "Sencha", parent_id: green.id)
      SugarSpec::Category.create!(name: "Coffee")
      categories = SugarSpec::Category.query.order_by(:name)
      parents = categories.where(children: SugarSpec::Category.query)
      parents.to_a.map(&.name).should eq(["Green", "Tea"])
      parents.to_sql.should contain(%(FROM "sugar_categories" AS "sugar_child" WHERE ))
      leaves = categories.where(children: not(SugarSpec::Category.query))
      leaves.to_a.map(&.name).should eq(["Coffee", "Sencha"])
      grandparents = categories.where(children: SugarSpec::Category.query.where(
        children: SugarSpec::Category.query))
      grandparents.to_a.map(&.name).should eq(["Tea"])
      grandparents.to_sql.should contain(%("sugar_child"."parent_id" = "sugar_child_1"."id"))
      named = categories.where(children: SugarSpec::Category.query.where(
        children: SugarSpec::Category.query.where(name: "Sencha")))
      named.to_a.map(&.name).should eq(["Tea"])
    end
  end

  it "skips a row another transaction holds, or raises LockNotAvailable without waiting" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      first = SugarSpec::Team.create!(name: "Acme")
      second = SugarSpec::Team.create!(name: "Brew")
      queue = SugarSpec::Team.query.order_by(:id).limit(1)
      claimed = [] of Int64
      SugarSpec.while_held(-> { claimed << queue.lock(wait: :skip_locked).first!.id }) do
        claimed << queue.lock(wait: :skip_locked).first!.id
        error = expect_raises(SugarORM::LockNotAvailable) do
          SugarSpec::Team.query.lock(wait: :nowait).find!(first.id)
        end
        error.cause.should be_a(PQ::PQError)
      end
      claimed.should eq([first.id, second.id])
    end
  end

  it "does not retry a transaction that met a held lock under NOWAIT" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      runs = 0
      hold = -> { SugarSpec::Team.query.lock.find!(team.id) }
      SugarSpec.while_held(hold, transaction: false) do
        expect_raises(SugarORM::LockNotAvailable) do
          SugarORM::Repo.transaction(retries: 2) do
            runs += 1
            SugarSpec::Team.query.lock(wait: :nowait).find!(team.id)
          end
        end
      end
      runs.should eq(1)
    end
  end

  it "lets a child row reference a parent locked FOR NO KEY UPDATE, but not FOR UPDATE" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      team = SugarSpec::Team.create!(name: "Acme")
      insert = ->(email : String) do
        SugarORM.sql_exec("SET LOCAL lock_timeout = '200ms'")
        SugarSpec::User.create!(email: email, team_id: team.id)
      end
      SugarSpec.while_held(-> { SugarSpec::Team.query.lock(:no_key_update).find!(team.id) }) do
        insert.call("one@caramel.dev")
      end
      SugarSpec.while_held(-> { SugarSpec::Team.query.lock.find!(team.id) }) do
        expect_raises(SugarORM::LockNotAvailable) { insert.call("two@caramel.dev") }
      end
      SugarSpec::User.query.to_a.map(&.email).should eq(["one@caramel.dev"])
    end
  end

  it "keeps the rows either query matches with or, and ANDs what follows" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarSpec::Team.create!(name: "Acme", seats: 3)
      SugarSpec::Team.create!(name: "Brew", seats: 8, archived: true)
      SugarSpec::Team.create!(name: "Cask", seats: 8, billing_email: "pay@cask.test")
      SugarSpec::Team.create!(name: "Dram", seats: 8)
      teams = SugarSpec::Team.query
      names = ->(query : SugarSpec::Team::QueryOf(NamedTuple())) do
        query.order_by(:name).to_a.map(&.name)
      end
      either = teams.where("seats < ?", 5).or(teams.where(archived: true))
      either.to_sql.should end_with(%(WHERE ((((seats < $1))) OR (("archived" = $2)))))
      either.where(seats: 8).to_sql.should end_with(%(("archived" = $2)\)\) AND "seats" = $3))
      names.call(either).should eq(["Acme", "Brew"])
      names.call(either.where(seats: 8)).should eq(["Brew"])
      names.call(either.rest).should eq(["Cask", "Dram"])
      no_email = teams.where(billing_email: nil, seats: 8).or(teams.where(name: "Cask"))
      names.call(no_email).should eq(["Brew", "Cask", "Dram"])
      names.call(teams.where(name: "Acme").or(teams.where(name: "Dram").or(teams.where(seats: 3))))
        .should eq(["Acme", "Dram"])
    end
  end

  it "refuses an or without conditions, or whose other query orders, limits, joins or locks" do
    teams = SugarSpec::Team.query
    acme = teams.where(name: "Acme")
    expect_raises(ArgumentError, "or takes a query with conditions") { teams.or(acme) }
    expect_raises(ArgumentError, "or takes a query with conditions to add") { acme.or(teams) }
    expect_raises(ArgumentError, "or takes a query without limit or offset") do
      acme.limit(1).or(acme)
    end
    message = "or adds only the other query's conditions"
    expect_raises(ArgumentError, message) { acme.or(acme.order_by(:name)) }
    expect_raises(ArgumentError, message) { acme.or(acme.limit(1)) }
    expect_raises(ArgumentError, message) { acme.or(acme.lock) }
  end

  it "rejects an update of a record that changed since it was loaded" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      stored = SugarSpec::Sale.create!(tea_id: 1_i64, sold: 1)
      stored.lock_version.should eq(0)
      first = SugarSpec::Sale::Count.new(stored, sold: 2)
      second = SugarSpec::Sale::Count.new(stored, sold: 3)
      SugarORM::Repo.update(first)
      first.saved?.should be_true
      first.record.lock_version.should eq(1)

      SugarORM::Repo.update(second)
      second.saved?.should be_false
      second.stale?.should be_true
      second.errors.should eq({"_base" => ["Record changed since you loaded it"]})
      SugarSpec::Sale.query.find!(stored.id).sold.should eq(2)
    end
  end

  it "checks the version a changeset is given, without a statement when it is old" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      stored = SugarSpec::Sale.create!(tea_id: 1_i64, sold: 1)
      current = SugarORM::Repo.update(SugarSpec::Sale::Count.new(stored, sold: 2)).record
      current.lock_version.should eq(1)

      old = SugarSpec::Sale::Count.new(current, sold: 9, lock_version: 0)
      delta = SugarSpec.statements { SugarORM::Repo.update(old) }
      delta.should eq(0)
      old.stale?.should be_true
      old.errors.should eq({"_base" => ["Record changed since you loaded it"]})

      fresh = SugarSpec::Sale::Count.new(current, sold: 9, lock_version: 1)
      SugarORM::Repo.update(fresh).saved?.should be_true
      fresh.record.lock_version.should eq(2)
      SugarSpec::Sale.query.find!(stored.id).sold.should eq(9)
    end
  end

  it "reports a deleted record as gone, not stale, and bumps updated_at on success" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      stored = SugarSpec::Sale.create!(tea_id: 1_i64, sold: 1)
      owner.exec("UPDATE sugar_sales SET updated_at = '2000-01-01' WHERE id = $1", stored.id)
      bumped = SugarORM::Repo.update(SugarSpec::Sale::Count.new(stored, sold: 2))
      bumped.record.updated_at.should be > Time.utc(2001, 1, 1)

      owner.exec("DELETE FROM sugar_sales WHERE id = $1", stored.id)
      gone = SugarORM::Repo.update(SugarSpec::Sale::Count.new(bumped.record, sold: 3))
      gone.saved?.should be_false
      gone.stale?.should be_false
      gone.errors.should eq({"_base" => ["Record no longer exists"]})
    end
  end

  it "reads the row on an update with no changes, and reports a deleted one as gone" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      team = SugarSpec::Team.create!(name: "Acme")
      owner.exec("UPDATE sugar_teams SET updated_at = '2000-01-01' WHERE id = $1", team.id)
      unchanged = SugarSpec::Team::UpdateChangeset.new(team, seats: team.seats)
      delta = SugarSpec.statements { SugarORM::Repo.update(unchanged) }
      delta.should eq(1)
      unchanged.saved?.should be_true
      unchanged.record.seats.should eq(team.seats)
      unchanged.record.updated_at.should be < Time.utc(2001, 1, 1)

      owner.exec("DELETE FROM sugar_teams WHERE id = $1", team.id)
      gone = SugarORM::Repo.update(SugarSpec::Team::UpdateChangeset.new(team))
      gone.saved?.should be_false
      gone.stale?.should be_false
      gone.errors.should eq({"_base" => ["Record no longer exists"]})
    end
  end

  it "leaves the version alone on an update with no changes, and rejects a stale copy" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      stored = SugarSpec::Sale.create!(tea_id: 1_i64, sold: 1)
      owner.exec("UPDATE sugar_sales SET updated_at = '2000-01-01' WHERE id = $1", stored.id)
      unchanged = SugarORM::Repo.update(SugarSpec::Sale::Count.new(stored, sold: 1))
      unchanged.saved?.should be_true
      unchanged.record.lock_version.should eq(0)
      unchanged.record.updated_at.should be < Time.utc(2001, 1, 1)
      SugarSpec::Sale.query.find!(stored.id).lock_version.should eq(0)

      SugarORM::Repo.update(SugarSpec::Sale::Count.new(stored, sold: 2)).saved?.should be_true
      stale = SugarORM::Repo.update(SugarSpec::Sale::Count.new(stored, sold: 1))
      stale.saved?.should be_false
      stale.stale?.should be_true
      stale.errors.should eq({"_base" => ["Record changed since you loaded it"]})
      SugarSpec::Sale.query.find!(stored.id).sold.should eq(2)
    end
  end

  it "upserts one row per key: the second call updates what update: names" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      first = SugarORM::Repo.insert(SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 1))
      second = SugarORM::Repo.insert(SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 4))
      first.saved?.should be_true
      second.saved?.should be_true
      second.record.id.should eq(first.record.id)
      second.record.sold.should eq(4)
      second.record.lock_version.should eq(1)
      SugarSpec::Sale.query.where(tea_id: 7_i64).count.should eq(1)
    end
  end

  it "returns the existing row when an upsert names no update fields" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      first = SugarORM::Repo.insert(SugarSpec::Sale::Seed.new(tea_id: 7_i64, sold: 1))
      second = nil
      delta = SugarSpec.statements do
        second = SugarORM::Repo.insert(SugarSpec::Sale::Seed.new(tea_id: 7_i64, sold: 8))
      end
      delta.should eq(2)
      stored = second.not_nil!
      stored.saved?.should be_true
      stored.record.id.should eq(first.record.id)
      stored.record.sold.should eq(1)
      stored.record.lock_version.should eq(0)
      SugarSpec::Sale.query.count.should eq(1)
    end
  end

  it "requires an upsert's key once, and writes nothing without it" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      keyless = SugarSpec::Sale::Seed.new(sold: 1)
      keyless.errors.should eq({"tea_id" => ["is required"]})
      delta = SugarSpec.statements { SugarORM::Repo.insert(keyless).saved?.should be_false }
      delta.should eq(0)
      SugarSpec::Sale.query.count.should eq(0)
    end
  end

  it "leaves one row when two transactions upsert one key and DO NOTHING" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      results = [] of SugarSpec::Sale::Seed
      first = -> { results << SugarORM::Repo.insert(upsert_seed(1)) }
      second = -> { results << SugarORM::Repo.insert(upsert_seed(2)) }
      SugarSpec.contend(owner, first, second)
      results.map(&.saved?).should eq([true, true])
      results.map(&.record.id).uniq!.size.should eq(1)
      results.map(&.record.sold).should eq([1, 1])
      SugarSpec::Sale.query.where(tea_id: 9_i64).count.should eq(1)
    end
  end

  it "leaves one row when two transactions upsert one key and DO UPDATE" do
    SugarSpec.with_tables(owner_url, runtime_url) do |owner|
      results = [] of SugarSpec::Sale::Record
      first = -> { results << SugarORM::Repo.insert(upsert_record(1)) }
      second = -> { results << SugarORM::Repo.insert(upsert_record(2)) }
      SugarSpec.contend(owner, first, second)
      results.map(&.saved?).should eq([true, true])
      results.map(&.record.id).uniq!.size.should eq(1)
      results.last.record.sold.should eq(2)
      results.last.record.lock_version.should eq(1)
      SugarSpec::Sale.query.where(tea_id: 9_i64).count.should eq(1)
      SugarSpec::Sale.query.find!(results.first.record.id).sold.should eq(2)
    end
  end

  it "inserts many changesets in one statement and gives each its record" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      opened = [1, 2, 3].map { |tea| SugarSpec::Sale::Open.new(tea_id: tea.to_i64, sold: tea) }
      saved = false
      delta = SugarSpec.statements { saved = SugarORM::Repo.insert_all(opened) }
      saved.should be_true
      delta.should eq(1)
      opened.map(&.saved?).should eq([true, true, true])
      opened.map(&.record.tea_id).should eq([1_i64, 2_i64, 3_i64])
      opened.map(&.record.sold).should eq([1, 2, 3])
      opened.map(&.record.id).uniq!.size.should eq(3)
      SugarSpec::Sale.query.count.should eq(3)
    end
  end

  it "inserts one statement per set of columns the changesets write" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      opened = [
        SugarSpec::Sale::Open.new(tea_id: 1_i64, sold: 2),
        SugarSpec::Sale::Open.new(tea_id: 2_i64),
        SugarSpec::Sale::Open.new(tea_id: 3_i64, sold: 5),
      ]
      delta = SugarSpec.statements { SugarORM::Repo.insert_all(opened).should be_true }
      delta.should eq(2)
      opened.map(&.record.tea_id).should eq([1_i64, 2_i64, 3_i64])
      opened.map(&.record.sold).should eq([2, 0, 5])
    end
  end

  it "writes nothing and returns false when one changeset is invalid" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      opened = [
        SugarSpec::Sale::Open.new(tea_id: 1_i64, sold: 1),
        SugarSpec::Sale::Open.new(tea_id: 0_i64, sold: 1),
      ]
      saved = true
      delta = SugarSpec.statements { saved = SugarORM::Repo.insert_all(opened) }
      saved.should be_false
      delta.should eq(0)
      opened[1].errors.has_key?("tea_id").should be_true
      opened.map(&.saved?).should eq([false, false])
      SugarSpec::Sale.query.count.should eq(0)
    end
  end

  it "raises the violation a statement breaks and saves none of the changesets" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      opened = [
        SugarSpec::Sale::Open.new(tea_id: 5_i64, sold: 1),
        SugarSpec::Sale::Open.new(tea_id: 5_i64, sold: 2),
      ]
      expect_raises(SugarORM::UniqueViolation) { SugarORM::Repo.insert_all(opened) }
      SugarSpec::Sale.query.count.should eq(0)
      opened.map(&.saved?).should eq([false, false])
    end
  end

  it "upserts many changesets: DO UPDATE answers each with its row" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      first = SugarORM::Repo.insert(SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 1))
      records = [
        SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 4),
        SugarSpec::Sale::Record.new(tea_id: 8_i64, sold: 2),
      ]
      SugarORM::Repo.insert_all(records).should be_true
      records[0].record.id.should eq(first.record.id)
      records[0].record.sold.should eq(4)
      records[0].record.lock_version.should eq(1)
      records[1].record.sold.should eq(2)
    end
  end

  it "upserts many changesets: DO NOTHING reads the rows it left alone" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      SugarORM::Repo.insert(SugarSpec::Sale::Seed.new(tea_id: 7_i64, sold: 1))
      seeds = [
        SugarSpec::Sale::Seed.new(tea_id: 7_i64, sold: 9),
        SugarSpec::Sale::Seed.new(tea_id: 9_i64, sold: 3),
      ]
      delta = SugarSpec.statements { SugarORM::Repo.insert_all(seeds).should be_true }
      delta.should eq(2)
      seeds[0].record.sold.should eq(1)
      seeds[1].record.sold.should eq(3)
    end
  end

  it "refuses two changesets of one upsert key" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      records = [
        SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 1),
        SugarSpec::Sale::Record.new(tea_id: 7_i64, sold: 2),
      ]
      expect_raises(ArgumentError, "insert_all got two changesets with the same tea_id") do
        SugarORM::Repo.insert_all(records)
      end
    end
  end

  it "stores a Time column to the microsecond" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      at = Time.utc(2026, 1, 2, 3, 4, 5, nanosecond: 123_456_000)
      opened = [SugarSpec::Sale::Open.new(tea_id: 4_i64, sold: 1, closed_at: at)]
      SugarORM::Repo.insert_all(opened).should be_true
      opened[0].record.closed_at.should eq(at)
    end
  end

  it "inserts no changesets with no statement" do
    SugarSpec.with_tables(owner_url, runtime_url) do
      none = [] of SugarSpec::Sale::Open
      saved = false
      delta = SugarSpec.statements { saved = SugarORM::Repo.insert_all(none) }
      saved.should be_true
      delta.should eq(0)
    end
  end
end
