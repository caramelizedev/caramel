require "./schemas"

class User::CreateChangeset < SugarORM::Changeset(User)
  param email : String
  param team_id : Int64

  def validate(cs)
    cs.validate_required(:email)
    cs.unique_constraint(:email)
  end
end

record Payload, kind : String, tags : Array(String) do
  include JSON::Serializable
end

struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
    field extra : JSON::Any?, codec: SugarORM::JSONB(JSON::Any)
    index :payload, gin: true
  end
end

def exercise(db : DB::Database)
  SugarORM::Repo.database = db
  team = Team.create!(name: "Acme")
  Team.create(db, name: "Beta").saved?
  team = team.update!(seats: 10, billing_email: "billing@acme.com")
  team.update(db, seats: 11).errors
  User.create!(db, email: "founder@caramel.dev", team_id: team.id)
  SugarORM::Repo.update(Team::UpdateChangeset.new(team, seats: 12)).record.seats
  SugarORM::Repo.insert(Team::DefaultChangeset.new(name: "Gamma", owner_id: nil)).saved?

  Team::Query.where(name: "Acme").first!(db).seats
  User::Query.where(team_id: team.id).count(db)
  Team.query.active.larger_than(3).where(id: [1_i64], seats: 1..5, billing_email: nil).order_by(:name, :desc).limit(5).offset(1).to_a.map(&.name)
  Team.query.where("seats > ?", 3).each { |row| row.with(name: "copy").name }
  Team.query.where(billing_email: nil).where(owner_id: team.owner_id || 0_i64).to_a
  Team::Query.where(owner_id: nil).count(db)
  Team.query.where(name: not("Beta"), seats: over(3), billing_email: not(nil)).to_a
  Team.query.where(billing_email: not("a@b.c", unknown: :drop),
    name: containing("ac", any_case: true)).to_a
  Team.query.where(id: not(3), name: not(starting_with("Z"))).to_a
  User.query.where(team: Team.query.active)
    .where(team: not(Team.query.where(archived: true))).to_a
  Team.query.where(owner: not(User.query.where(email: "x"), unknown: :drop)).count(db)

  Team.query.preload(:users).preload(:owner).preload(:profile).to_a.each do |loaded|
    loaded.users.each { |user| user.email }
    loaded.owner.try(&.email)
    loaded.profile.try(&.bio)
    loaded.name
  end
  User.query.preload(:team).find!(1).team.name
  Team.query.preload(:users).find(team.id).try(&.users.size)
  User.query.joins(:team, Team.query.active).order_by_joined(:team, :name, :desc).to_a
  User.query.joins(:team).count(db)
  Team.query.min_text(:seats)
  Team.query.max_text(db, :seats)
  Team.query.avg_text(:seats)
  Team.query.group_count(:archived)
  User.query.each_batch(100) { |batch| batch.map(&.email) }
  User.query.page(10, after: 5_i64, direction: :desc).records.map(&.email)
  Event.query.where(payload: containing({kind: "refund", tags: ["late"]})).to_a.map(&.payload.kind)
  Event.query.where(extra: containing(JSON.parse(%({"a": 1})))).count(db)
  Event.query.where(payload: not(containing({tags: ["spam"]}), unknown: :drop)).count(db)
  Event.query.where(payload: containing({"kind" => "any key", "unchecked" => 1})).count(db)
  newest = Team.query.page(10, by: :created_at, direction: :desc)
  Team.query.page(10, by: :created_at, after: newest.after, direction: :desc).records.map(&.name)
  User.query.page(db, 10, by: :email, after: {"a@b.c", 5_i64}).after.try(&.[0].upcase)
  SugarORM::Repo.transaction(retries: 2) { SugarORM::Repo.exec("SELECT 1") }

  SugarORM::Repo.transaction do
    SugarORM.sql("SELECT team_id, count(*) AS total FROM users GROUP BY team_id", as: {team_id: Int64, total: Int64}).first?.try(&.[:total])
    SugarORM.sql_exec("UPDATE teams SET seats = seats + $1", 1)
    SugarORM::Repo.transaction { SugarORM::Repo.rollback }
  end
  team.delete
  SugarORM::Catalog.declared.map(&.name)
  team.to_json
  SugarORM.sql(db, "SELECT 1::bigint AS one", as: {one: Int64}).first[:one]
  SugarORM.sql_exec(db, "DELETE FROM users WHERE email = $1", "gone@caramel.dev")
  SugarORM::Repo.insert(db, Team::DefaultChangeset.new(name: "Delta")).saved?
  Team::Query.each(db) { |row| row.id }
  Team.query.exists?(db) && Team.query.delete_all(db)
  Team.query.where(archived: true).update_all(db, seats: 3, billing_email: nil)
  Team.query.active.update_all(archived: true) + User.query.update_all(team_id: 1)
  Team.query.preload(:users, User.query.where(email: "a@b.c").order_by(:email)).to_a(db)
  Team::Query.preload(:profile, Profile.query.order_by(:id, :desc)).to_a(db)
  Team.query.where(users: User.query.where(email: "a@b.c"), profile: not(Profile.query)).to_a(db)
  Team.query.preload(:users).where(seats: 3).or(Team.query.where(archived: true)).to_a(db)
end

exercise(DB.open("postgres://unused@localhost/unused")) if ARGV.includes?("--never")
