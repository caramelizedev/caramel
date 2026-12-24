require "spec"
require "./support/unit_schemas"

private alias Default = SugarUnit::Team::DefaultChangeset
private alias Update = SugarUnit::Team::UpdateChangeset
private alias Profile = SugarUnit::Team::ProfileChangeset

describe SugarORM::Changeset do
  it "validates inclusion of a codec field against values of its type" do
    ok = SugarUnit::Ticket::GradeChangeset.new(grade: SugarUnit::Grade::Premium)
    ok.errors.should be_empty
    bad = SugarUnit::Ticket::GradeChangeset.new(grade: SugarUnit::Grade::Basic)
    bad.errors["grade"].should eq(["is invalid"])
  end

  it "refuses to insert a changeset that names a version" do
    changeset = SugarUnit::Counter::Count.new(label: "tea", lock_version: 1)
    expect_raises(ArgumentError, /only an update checks/) do
      SugarORM::Repo.insert(changeset)
    end
  end

  it "runs validate(cs) on construction" do
    changeset = Update.new(SugarUnit.team, seats: 0, billing_email: "not-an-address")
    changeset.valid?.should be_false
    changeset.errors.should eq({
      "seats"         => ["must be greater than 0"],
      "billing_email" => ["has invalid format"],
    })
    valid = Update.new(SugarUnit.team, seats: 10, billing_email: "billing@acme.com")
    valid.valid?.should be_true
  end

  it "keeps only the changes that differ from the record" do
    team = SugarUnit.team(seats: 10)
    changeset = Update.new(team, seats: 10, billing_email: "billing@acme.com")
    expected = {"billing_email" => "billing@acme.com"} of String => SugarORM::Value
    changeset.changes.should eq(expected)
    Update.new(team, seats: 10).changes.should be_empty
    billed = team.with(billing_email: "a@b.c")
    cleared = {"billing_email" => nil} of String => SugarORM::Value
    Update.new(billed, billing_email: nil).changes.should eq(cleared)
  end

  it "validates only changed values, so an unchanged invalid value is not re-reported" do
    team = SugarUnit.team(seats: 0)
    Update.new(team, billing_email: "a@b.c").valid?.should be_true
  end

  it "requires every NOT NULL column without a default on insert, " \
     "and rejects nil for NOT NULL columns" do
    Default.new(seats: 3).errors.should eq({"name" => ["is required"]})
    Default.new(name: "Acme").valid?.should be_true
    Default.new(name: "Acme", seats: nil).errors.should eq({"seats" => ["is required"]})
    Update.new(SugarUnit.team, seats: nil).errors.should eq({"seats" => ["is required"]})
    member = SugarUnit::Member::DefaultChangeset.new(email: "a@b.c")
    member.errors.should eq({"team_id" => ["is required"]})
  end

  it "applies presence, length, inclusion, less_than and required validations" do
    team = SugarUnit.team
    errors = Profile.new(team, name: " ", motto: "nope", seats: 100).errors
    errors.should eq({
      "name"          => ["can't be blank", "should be at least 2 character(s)"],
      "motto"         => ["is invalid"],
      "seats"         => ["must be less than 100"],
      "billing_email" => ["needs an address"],
    })
    long = Profile.new(team, name: "A very long name")
    long.errors["name"].should eq(["should be at most 10 character(s)"])
    complete = Profile.new(team, name: "Go", motto: "go", billing_email: "x@y.z")
    complete.valid?.should be_true
    Profile.new(team.with(billing_email: "x@y.z"), name: "Go").valid?.should be_true
  end

  it "exposes the original record for an update and refuses one for an unsaved insert" do
    team = SugarUnit.team
    update = Update.new(team, seats: 11)
    update.record.should eq(team)
    update.saved?.should be_false
    insert = Default.new(name: "New")
    insert.insert?.should be_true
    expect_raises(SugarORM::Error, /has not been inserted/) { insert.record }
  end

  it "accepts errors added by callers and reports them through Invalid" do
    changeset = Update.new(SugarUnit.team, seats: 3)
    changeset.add_error(:seats, "exceeds the plan")
    changeset.add_error("_base", "Team is locked")
    changeset.valid?.should be_false
    expected = "SugarUnit::Team::UpdateChangeset is invalid: " \
               "seats exceeds the plan; Team is locked"
    SugarORM::Invalid.new(changeset).message.should eq(expected)
  end

  it "rejects the wrong kind of Repo operation before touching a database" do
    insert = Default.new(name: "New")
    update = Update.new(SugarUnit.team, seats: 3)
    expect_raises(ArgumentError, /use SugarORM::Repo.insert/) do
      SugarORM::Repo.update(insert)
    end
    expect_raises(ArgumentError, /use SugarORM::Repo.update/) do
      SugarORM::Repo.insert(update)
    end
  end

  it "does not write an invalid changeset" do
    changeset = Default.new(seats: 3)
    before = SugarORM::Repo.statements_executed
    SugarORM::Repo.insert(changeset).saved?.should be_false
    SugarORM::Repo.statements_executed.should eq(before)
  end

  it "refuses check_constraint for a check the schema does not declare" do
    changeset = SugarUnit::Shelf::DefaultChangeset.new(stock: 1)
    expect_raises(ArgumentError, /declares no check named missing/) do
      changeset.check_constraint(:missing)
    end
  end

  it "refuses check_constraint without on: for an expression check" do
    changeset = SugarUnit::Shelf::DefaultChangeset.new(stock: 1)
    expect_raises(ArgumentError, /names an expression check/) do
      changeset.check_constraint(:reserved_within_stock)
    end
    changeset.check_constraint(:reserved_within_stock, on: :reserved)
  end

  it "mints a UUID-keyed insert's id when it is built, and keeps an id param gives" do
    minted = SugarUnit::Badge::DefaultChangeset.new(label: "gold", team_id: 7_i64)
    minted.id.version.should eq(UUID::Version::V7)
    minted.changes["id"].should eq(minted.id)
    given = SugarORM.uuid7
    SugarUnit::Badge::Grant.new(id: given, label: "gold", team_id: 7_i64).id.should eq(given)
  end

  it "refuses an update that changes the record's id" do
    badge = SugarUnit::Badge.new(id: SugarORM.uuid7, label: "gold", team_id: 7_i64)
    moved = SugarUnit::Badge::Grant.new(badge, id: SugarORM.uuid7)
    moved.errors.should eq({"id" => ["cannot be changed"]})
    SugarUnit::Badge::Grant.new(badge, id: badge.id).valid?.should be_true
  end

  it "has no id for an Int64-keyed insert, which the database numbers" do
    expect_raises(SugarORM::Error, /the database assigns SugarUnit::Team's Int64 id/) do
      Default.new(name: "Acme").id
    end
    Update.new(SugarUnit.team, seats: 3).id.should eq(7_i64)
  end
end

describe "A derived field" do
  article = SugarUnit::Article.new(id: 3_i64, title: "Tea Time", slug: "tea-time",
    subtitle: nil, subtitle_key: nil)

  it "is filled by every changeset that writes the field it derives from" do
    inserted = SugarUnit::Article::DefaultChangeset.new(title: "Hello, World!", subtitle: "Hi")
    expected = {
      "title" => "Hello, World!", "slug" => "hello-world",
      "subtitle" => "Hi", "subtitle_key" => "hi",
    } of String => SugarORM::Value
    inserted.changes.should eq(expected)
    SugarUnit::Article::DefaultChangeset.new(article, subtitle: nil).changes.should be_empty
    SugarUnit::Article::Retitle.new(article, title: "Tea  time").changes
      .should eq({"title" => "Tea  time"} of String => SugarORM::Value)
    SugarUnit::Article::Retitle.new(article, title: "Tea for Two").changes
      .should eq({"title" => "Tea for Two", "slug" => "tea-for-two"} of String => SugarORM::Value)
  end

  it "puts its errors on the field it derives from, once" do
    SugarUnit::Article::DefaultChangeset.new.errors.should eq({"title" => ["is required"]})
    SugarUnit::Article::DefaultChangeset.new(title: nil).errors
      .should eq({"title" => ["is required"]})
    SugarUnit::Article.__sugar_error_column("slug").should eq("title")
    SugarUnit::Article.__sugar_error_column("subtitle").should eq("subtitle")
  end

  it "computes its value with the block it declares, nil included" do
    SugarUnit::Article::SUGAR_FIELDS[:slug][:derived_from].should eq("title")
    SugarUnit::Article.__sugar_derive_slug("A Day Out").should eq("a-day-out")
    SugarUnit::Article.__sugar_derive_subtitle_key(nil).should be_nil
  end
end

describe "A changeset's belongs_to params" do
  it "are named in BelongsToParam, which only a changeset with one declares" do
    names = SugarUnit::Loan::DefaultChangeset::BelongsToParam.names
    names.should eq(["TeamId", "MemberId", "CharterId"])
    SugarUnit::Badge::Grant::BelongsToParam.names.should eq(["TeamId"])
    grant = SugarUnit::Badge::Grant.new(id: UUID.v4, label: "Gold", team_id: 1_i64)
    grant.responds_to?(:foreign_key_constraint).should be_true
    Update.new(SugarUnit.team, seats: 3).responds_to?(:foreign_key_constraint).should be_false
  end
end

describe SugarORM::ForeignKeyViolation do
  it "is on a column's key when its table and SugarORM's or PostgreSQL's name match" do
    ours = SugarORM::ForeignKeyViolation.new("missing", "unit_loans", "fk_unit_loans_team_id")
    ours.on?("unit_loans", "team_id").should be_true
    ours.on?("unit_loans", "member_id").should be_false
    ours.on?("unit_teams", "team_id").should be_false
    raw = SugarORM::ForeignKeyViolation.new("missing", "unit_loans", "unit_loans_team_id_fkey")
    raw.on?("unit_loans", "team_id").should be_true
    nameless = SugarORM::ForeignKeyViolation.new("missing", nil, "fk_unit_loans_team_id")
    nameless.on?("unit_loans", "team_id").should be_false
  end

  it "is on a key whose name the schema cut and hashed to fit 63 bytes" do
    table = SugarUnit::Chronicle.__sugar_table_name
    name = SugarUnit::Chronicle.__sugar_foreign_keys.first.name
    name.should eq(SugarORM::Catalog.foreign_key_name(table, "team_id"))
    name.bytesize.should eq(63)
    name.should start_with("fk_unit_chronicles_of_the_lending_library_and_its_many_")
    SugarORM::Catalog.foreign_key_name("unit_loans", "team_id").should eq("fk_unit_loans_team_id")
    SugarORM::ForeignKeyViolation.new("missing", table, name).on?(table, "team_id")
      .should be_true
  end
end
