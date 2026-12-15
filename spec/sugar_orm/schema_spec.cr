require "spec"
require "json"
require "./support/unit_schemas"

private alias Catalog = SugarORM::Catalog

describe SugarORM::Schema do
  it "describes its table for the migration engine " \
     "with PostgreSQL types, literal defaults and intent" do
    table = SugarUnit::Team.__sugar_table
    table.name.should eq("unit_teams")
    table.columns.should eq([
      Catalog::Column.new("id", "bigint", false, nil, primary: true, identity: true),
      Catalog::Column.new("name", "text", false, nil),
      Catalog::Column.new("seats", "integer", false, "5"),
      Catalog::Column.new("ratio", "double precision", false, "2.5"),
      Catalog::Column.new("archived", "boolean", false, "false"),
      Catalog::Column.new("motto", "text", false, "'it''s on'"),
      Catalog::Column.new("billing_email", "text", true, nil, renamed_from: "email"),
      Catalog::Column.new("created_at", "timestamp with time zone", false, "CURRENT_TIMESTAMP"),
      Catalog::Column.new("updated_at", "timestamp with time zone", false, "CURRENT_TIMESTAMP"),
      Catalog::Column.new("owner_id", "bigint", true, nil),
    ])
    table.indexes.should eq([
      Catalog::Index.new("index_unit_teams_on_owner_id", ["owner_id"]),
      Catalog::Index.new("index_unit_teams_on_name", ["name"], unique: true),
      Catalog::Index.new("index_unit_teams_on_seats_and_archived", ["seats", "archived"]),
    ])
    owner = Catalog::ForeignKey.new("fk_unit_teams_owner_id", ["owner_id"], "unit_members")
    table.foreign_keys.should eq([owner])
    table.drops.should eq(["legacy_code"])
  end

  it "describes a version field as a NOT NULL integer that starts at 0" do
    SugarUnit::Counter.__sugar_table.columns.should eq([
      Catalog::Column.new("id", "bigint", false, nil, primary: true, identity: true),
      Catalog::Column.new("label", "text", false, nil),
      Catalog::Column.new("lock_version", "integer", false, "0"),
    ])
    SugarUnit::Counter.__sugar_version_column.should eq("lock_version")
    SugarUnit::Team.__sugar_version_column.should be_nil
    SugarUnit::Counter.new(id: 1_i64, label: "tea").lock_version.should eq(0)
  end

  it "lists the unique indexes an upsert may target" do
    SugarUnit::Team::SUGAR_UNIQUE_INDEXES.should eq({"name" => ["name"]})
    SugarUnit::Counter::SUGAR_UNIQUE_INDEXES.should be_empty
  end

  it "types codec columns by the codec's SQL type and gives them no default" do
    SugarUnit::Quote.__sugar_table.columns.should eq([
      Catalog::Column.new("id", "bigint", false, nil, primary: true, identity: true),
      Catalog::Column.new("price", "numeric(20,8)", false, nil),
      Catalog::Column.new("fee", "numeric(20,8)", true, nil),
      Catalog::Column.new("snapshot", "jsonb", false, nil),
      Catalog::Column.new("extra", "jsonb", true, nil),
    ])
  end

  it "reads codec columns as text and encodes values through the codec" do
    SugarUnit::Quote.__sugar_select_list.should eq(
      %("id", "price"::text, "fee"::text, "snapshot"::text, "extra"::text)
    )
    quote = SugarUnit::Quote.new(
      id: 1_i64, price: "1.50", snapshot: SugarUnit::Snapshot.new(3)
    )
    quote.__sugar_get("price").should eq("1.50")
    quote.__sugar_get("fee").should be_nil
    quote.__sugar_get("snapshot").should eq(%({"total":3}))
  end

  it "accepts only numeric, numeric(P,S), jsonb, text and date codec column types" do
    ["numeric", "numeric(20,8)", "numeric(5,5)", "jsonb", "text", "date"].each do |type|
      SugarORM::Codec.checked_sql_type(type).should eq(type)
    end
    ["decimal", "numeric(3,4)", "json", "numeric(1001,2)", "timestamp", "Date", "date(3)",
     "date "].each do |type|
      expect_raises(ArgumentError, "must be numeric, numeric(P,S), jsonb, text or date") do
        SugarORM::Codec.checked_sql_type(type)
      end
    end
  end

  it "stores a SugarORM::Date in a nullable or required date column read as text" do
    SugarUnit::Deadline.__sugar_table.columns.should eq([
      Catalog::Column.new("id", "bigint", false, nil, primary: true, identity: true),
      Catalog::Column.new("due_on", "date", false, nil),
      Catalog::Column.new("done_on", "date", true, nil),
    ])
    SugarUnit::Deadline.__sugar_select_list.should eq(
      %("id", "due_on"::text, "done_on"::text)
    )
    deadline = SugarUnit::Deadline.new(id: 1_i64, due_on: SugarORM::Date.new(2026, 10, 24))
    deadline.__sugar_get("due_on").should eq("2026-10-24")
    deadline.__sugar_get("done_on").should be_nil
    deadline.to_json.should eq(%({"id":1,"due_on":"2026-10-24","done_on":null}))
  end

  it "makes a NOT NULL belongs_to column, foreign key and index" do
    column = Catalog::Column.new("team_id", "bigint", false, nil)
    foreign_key = Catalog::ForeignKey.new("fk_unit_members_team_id", ["team_id"], "unit_teams")
    index = Catalog::Index.new("index_unit_members_on_team_id", ["team_id"])
    table = SugarUnit::Member.__sugar_table
    table.columns.last.should eq(column)
    table.foreign_keys.should eq([foreign_key])
    table.indexes.should eq([index])
  end

  it "defaults a UUID key to uuidv7() and types a foreign key after its target's key" do
    SugarUnit::Badge.__sugar_table.columns.should eq([
      Catalog::Column.new("id", "uuid", false, "uuidv7()", primary: true, identity: false),
      Catalog::Column.new("label", "text", false, nil),
      Catalog::Column.new("team_id", "bigint", false, nil),
    ])
    badge_id = Catalog::Column.new("badge_id", "uuid", false, nil)
    SugarUnit::Award.__sugar_table.columns.last.should eq(badge_id)
  end

  it "keeps an index name of up to 63 bytes and shortens a longer one with an FNV-1a hash" do
    names = SugarUnit::Bound.__sugar_table.indexes.map(&.name)
    names[0].should eq("index_unit_bounds_on_#{"a" * 41}")
    names[0].bytesize.should eq(62)
    names[1].should eq("index_unit_bounds_on_#{"b" * 42}")
    names[1].bytesize.should eq(63)
    full = "index_unit_bounds_on_#{"c" * 43}"
    full.bytesize.should eq(64)
    names[2].should eq("#{full[0, 54]}_#{Catalog.fnv8(full)}")
    names[2].bytesize.should eq(63)
    names[2].should start_with("index_unit_bounds_on_")
  end

  it "builds the same index name at run time as the schema macro, from the true FNV-1a" do
    Catalog.fnv8("hello").should eq("4f9f2cab")
    Catalog.fnv8("").should eq("811c9dc5")
    declared = SugarUnit::Bound.__sugar_table.indexes.map(&.name)
    Catalog.index_name("unit_bounds", ["a" * 41]).should eq(declared[0])
    Catalog.index_name("unit_bounds", ["b" * 42]).should eq(declared[1])
    Catalog.index_name("unit_bounds", ["c" * 43]).should eq(declared[2])
  end

  it "names a partial index after its predicate, the same at compile time and at run time" do
    indexes = SugarUnit::Login.__sugar_table.indexes
    live = Catalog.partial_index_name("unit_logins", ["email"], "deleted_at IS NULL")
    live.should match(/\Aindex_unit_logins_on_email_where_\d+\z/)
    deleted = Catalog.partial_index_name("unit_logins", ["deleted_at"], "deleted_at IS NOT NULL")
    long = Catalog.partial_index_name("unit_logins", ["c" * 43], "true")
    long.bytesize.should eq(63)
    long.should end_with("_where_#{Catalog.digest("true")}")
    Catalog.partial_index_name?("unit_logins", long).should be_true
    Catalog.partial_index_name?("unit_logins", "index_unit_logins_on_email").should be_false
    Catalog.partial_index_name?("unit_logins", "index_other_on_email_where_1").should be_false
    indexes.should eq([
      Catalog::Index.new(live, ["email"], unique: true, where: "deleted_at IS NULL"),
      Catalog::Index.new("index_unit_logins_on_email", ["email"]),
      Catalog::Index.new(deleted, ["deleted_at"], where: "deleted_at IS NOT NULL"),
      Catalog::Index.new(long, ["c" * 43], where: "true"),
    ])
    Catalog.digest("deleted_at IS NULL").should_not eq(Catalog.digest("deleted_at IS NOT NULL"))
  end

  it "maps a unique violation on a shortened index to its column" do
    column = "c" * 43
    violation = SugarORM::UniqueViolation.new(nil, "unit_bounds",
      SugarUnit::Bound.__sugar_table.indexes[2].name, [] of String)
    violation.on?("unit_bounds", column).should be_true
    violation.on?("unit_bounds", "b" * 42).should be_false
  end

  it "declares each foreign key's ON DELETE action" do
    SugarUnit::Loan.__sugar_table.foreign_keys.should eq([
      Catalog::ForeignKey.new("fk_unit_loans_team_id", ["team_id"], "unit_teams",
        on_delete: "CASCADE"),
      Catalog::ForeignKey.new("fk_unit_loans_member_id", ["member_id"], "unit_members",
        on_delete: "SET NULL"),
      Catalog::ForeignKey.new("fk_unit_loans_charter_id", ["charter_id"], "unit_charters",
        on_delete: "RESTRICT"),
    ])
  end

  it "turns range and expression checks into named catalog checks" do
    SugarUnit::Shelf.__sugar_table.checks.should eq([
      Catalog::Check.new("check_unit_shelves_stock", column: "stock", min: 0_i64, max: 10_i64),
      Catalog::Check.new("check_unit_shelves_reserved", column: "reserved", max: 100_i64),
      Catalog::Check.new("check_unit_shelves_reserved_within_stock",
        expression: "reserved <= stock"),
    ])
  end

  it "stores an enum field as text and checks it against a name that follows the members" do
    desk = SugarUnit::Desk.__sugar_table
    desk.columns.should eq([
      Catalog::Column.new("id", "bigint", false, nil, primary: true, identity: true),
      Catalog::Column.new("mood", "text", false, nil),
      Catalog::Column.new("last_mood", "text", true, nil),
    ])
    mood, last_mood = desk.checks
    mood.name.should match(/\Acheck_unit_desks_mood_\d+\z/)
    mood.expression.should eq(%("mood" IN ('calm', 'busy', 'on_hold')))
    last_mood.expression.should eq(%("last_mood" IN ('calm', 'busy', 'on_hold')))
    digest = mood.name.lchop("check_unit_desks_mood_")
    last_mood.name.should eq("check_unit_desks_last_mood_#{digest}")

    later = SugarUnit::LaterDesk.__sugar_table.checks.first
    later.expression.should eq(%("mood" IN ('calm', 'busy', 'on_hold', 'away')))
    later.name.should match(/\Acheck_unit_desks_later_mood_\d+\z/)
    later.name.lchop("check_unit_desks_later_mood_").should_not eq(digest)

    words = SugarUnit::Desk::SugarWordsMood
    words.sql_type.should eq("text")
    words.encode(SugarUnit::Mood::OnHold).should eq("on_hold")
    words.decode("on_hold").should eq(SugarUnit::Mood::OnHold)
    ["OnHold", "Busy", "BUSY", "1", "", " busy"].each do |text|
      expect_raises(ArgumentError, "is not a word of SugarUnit::Mood in mood") do
        words.decode(text)
      end
    end

    pinned = SugarUnit::PinnedDesk.__sugar_table.checks.first
    pinned.expression.should eq(%("mood" IN ('Calm', 'busy', 'held')))
    pinned.name.lchop("check_unit_desks_pinned_mood_").should_not eq(digest)
    pinned_words = SugarUnit::PinnedDesk::SugarWordsMood
    pinned_words.encode(SugarUnit::Mood::OnHold).should eq("held")
    pinned_words.encode(SugarUnit::Mood::Calm).should eq("Calm")
    pinned_words.decode("held").should eq(SugarUnit::Mood::OnHold)
    expect_raises(ArgumentError, "is not a word") { pinned_words.decode("on_hold") }
  end

  it "declares every concrete schema in the program, sorted by table name" do
    names = Catalog.declared.map(&.name)
    names.should eq(names.sort)
    names.should contain("unit_charters")
    names.should contain("unit_members")
    names.should contain("unit_teams")
    teams = Catalog.declared.find { |table| table.name == "unit_teams" }
    teams.should eq(SugarUnit::Team.__sugar_table)
  end

  it "is an immutable value: with returns a changed copy and leaves the original alone" do
    team = SugarUnit.team
    renamed = team.with(name: "Beta", billing_email: "b@example.com")
    renamed.name.should eq("Beta")
    renamed.billing_email.should eq("b@example.com")
    renamed.id.should eq(team.id)
    team.name.should eq("Acme")
    team.billing_email.should be_nil
    team.with(name: "Acme").should eq(team)
  end

  it "applies literal defaults and nil for nilable fields when built directly" do
    team = SugarUnit.team
    team.seats.should eq(5)
    team.ratio.should eq(2.5)
    team.archived.should be_false
    team.motto.should eq("it's on")
    team.owner_id.should be_nil
  end

  it "writes only the columns its json line lists, in that order" do
    json = SugarUnit.team(billing_email: "a@b.c").to_json
    columns = %w[id name seats created_at updated_at owner_id]
    JSON.parse(json).as_h.keys.should eq(columns)
    json.should_not contain("billing_email")
    json.should contain(%("created_at":"2026-01-01T00:00:00Z"))
    json.should_not contain("members")
    json.should_not contain("charter")
  end
end
