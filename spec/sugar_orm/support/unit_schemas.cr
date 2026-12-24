require "../../../src/sugar_orm"

module SugarUnit
  struct Team < SugarORM::Schema
    schema "unit_teams" do
      field id : Int64, primary: true
      field name : String
      field seats : Int32 = 5
      field ratio : Float64 = 2.5
      field archived : Bool = false
      field motto : String = "it's on"
      field billing_email : String?, renamed_from: :email
      timestamps
      has_many members : Member
      belongs_to owner : Member?
      has_one charter : Charter
      index :name, unique: true
      index :seats, :archived
      band seats, few: 1..3, many: 4..
      json :id, :name, :seats, :created_at, :updated_at, :owner_id
      drop_column :legacy_code
    end

    scope active { where(archived: false) }
    scope larger_than(seats : Int32) { where("seats > ?", seats) }
  end

  struct Member < SugarORM::Schema
    schema "unit_members" do
      field id : Int64, primary: true
      field email : String
      field joined_at : Time?
      belongs_to team : Team
    end
  end

  struct Charter < SugarORM::Schema
    schema "unit_charters" do
      field id : Int64, primary: true
      field body : String
      belongs_to team : Team
    end
  end

  struct Loan < SugarORM::Schema
    schema "unit_loans" do
      field id : Int64, primary: true
      belongs_to team : Team, on_delete: :cascade
      belongs_to member : Member?, on_delete: :set_null
      belongs_to charter : Charter, on_delete: :restrict
    end
  end

  struct Counter < SugarORM::Schema
    schema "unit_counters" do
      field id : Int64, primary: true
      field label : String
      field lock_version : Int32, version: true
    end
  end

  record Snapshot, total : Int32 do
    include JSON::Serializable
  end

  module PriceCodec
    def self.sql_type : String
      "numeric(20,8)"
    end

    def self.encode(value : String) : String
      value
    end

    def self.decode(text : String) : String
      text
    end
  end

  struct Quote < SugarORM::Schema
    schema "unit_quotes" do
      field id : Int64, primary: true
      field price : String, codec: PriceCodec
      field fee : String?, codec: PriceCodec
      field snapshot : Snapshot, codec: SugarORM::JSONB(Snapshot)
      field extra : Snapshot?, codec: SugarORM::JSONB(Snapshot)
    end
  end

  enum Grade
    Basic
    Premium
  end

  module GradeCodec
    def self.sql_type : String
      "text"
    end

    def self.encode(value : Grade) : String
      value.to_s
    end

    def self.decode(text : String) : Grade
      Grade.parse(text)
    end
  end

  struct Ticket < SugarORM::Schema
    schema "unit_tickets" do
      field id : Int64, primary: true
      field grade : Grade, codec: GradeCodec
    end
  end

  struct Deadline < SugarORM::Schema
    schema "unit_deadlines" do
      field id : Int64, primary: true
      field due_on : SugarORM::Date, codec: SugarORM::DateCodec
      field done_on : SugarORM::Date?, codec: SugarORM::DateCodec
      json :id, :due_on, :done_on
    end
  end

  enum Mood
    Calm
    Busy
    OnHold
  end

  enum MoodLater
    Calm
    Busy
    OnHold
    Away
  end

  struct Desk < SugarORM::Schema
    schema "unit_desks" do
      field id : Int64, primary: true
      field mood : Mood
      field last_mood : Mood?
    end
  end

  struct LaterDesk < SugarORM::Schema
    schema "unit_desks_later" do
      field id : Int64, primary: true
      field mood : MoodLater
    end
  end

  struct PinnedDesk < SugarORM::Schema
    schema "unit_desks_pinned" do
      field id : Int64, primary: true
      field mood : Mood, words: {on_hold: "held", calm: "Calm"}
    end
  end

  struct Shelf < SugarORM::Schema
    schema "unit_shelves" do
      field id : Int64, primary: true
      field stock : Int32 = 0
      field reserved : Int32 = 0
      check stock: 0..10, reserved: ..100
      check :reserved_within_stock, "reserved <= stock"
    end
  end

  struct Login < SugarORM::Schema
    schema "unit_logins" do
      field id : Int64, primary: true
      field email : String
      field deleted_at : Time?
      field ccccccccccccccccccccccccccccccccccccccccccc : Int32 = 0
      index :email, unique: true, where: "deleted_at IS NULL"
      index :email
      index :deleted_at, where: "deleted_at IS NOT NULL"
      index :ccccccccccccccccccccccccccccccccccccccccccc, where: "true"
    end
  end

  # Three indexes whose names are 62, 63 and 64 bytes: `index_unit_bounds_on_` is 21.
  struct Bound < SugarORM::Schema
    schema "unit_bounds" do
      field id : Int64, primary: true
      field aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa : Int32 = 0
      field bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb : Int32 = 0
      field ccccccccccccccccccccccccccccccccccccccccccc : Int32 = 0
      index :aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
      index :bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
      index :ccccccccccccccccccccccccccccccccccccccccccc, unique: true
    end
  end

  # Keyed by UUID, and referenced from an Int64-keyed schema that comes first.
  struct Award < SugarORM::Schema
    schema "unit_awards" do
      field id : Int64, primary: true
      belongs_to badge : Badge
    end
  end

  struct Badge < SugarORM::Schema
    schema "unit_badges" do
      field id : UUID, primary: true
      field label : String
      belongs_to team : Team
    end
  end

  # Its table's name is long enough that its key's name is cut and hashed to fit 63 bytes.
  struct Chronicle < SugarORM::Schema
    schema "unit_chronicles_of_the_lending_library_and_its_many_readers" do
      field id : Int64, primary: true
      belongs_to team : Team
    end
  end

  # A slug every changeset derives from the title.
  struct Article < SugarORM::Schema
    schema "articles" do
      field id : Int64, primary: true
      field title : String
      field slug : String, from: :title do |title|
        title.downcase.gsub(/[^a-z0-9]+/, "-").strip('-')
      end
      field subtitle : String?
      field subtitle_key : String?, from: :subtitle, &.try(&.downcase)
      index :slug, unique: true
    end
  end

  class Article::Retitle < SugarORM::Changeset(Article)
    param title : String

    def validate(cs)
      cs.unique_constraint(:slug, "is another article's", on: :title)
    end
  end

  class Badge::Grant < SugarORM::Changeset(Badge)
    param id : UUID
    param label : String
    param team_id : Int64
  end

  class Ticket::GradeChangeset < SugarORM::Changeset(Ticket)
    param grade : Grade

    def validate(cs)
      cs.validate_inclusion(:grade, in: [Grade::Premium])
    end
  end

  class Counter::Count < SugarORM::Changeset(Counter)
    param label : String
    param lock_version : Int32
  end

  class Team::UpdateChangeset < SugarORM::Changeset(Team)
    param seats : Int32
    param billing_email : String?

    def validate(cs)
      cs.validate_greater_than(:seats, 0)
      cs.validate_format(:billing_email, /\A[^@\s]+@[^@\s]+\z/)
    end
  end

  class Team::ProfileChangeset < SugarORM::Changeset(Team)
    param name : String
    param motto : String
    param seats : Int32
    param billing_email : String?

    def validate(cs)
      cs.validate_presence(:name)
      cs.validate_length(:name, min: 2, max: 10)
      cs.validate_inclusion(:motto, in: ["it's on", "go"])
      cs.validate_less_than(:seats, 100)
      cs.validate_required(:billing_email, message: "needs an address")
    end
  end

  def self.team(**overrides) : Team
    team = Team.new(
      id: 7_i64,
      name: "Acme",
      created_at: Time.utc(2026, 1, 1),
      updated_at: Time.utc(2026, 1, 2),
    )
    team.with(**overrides)
  end
end
