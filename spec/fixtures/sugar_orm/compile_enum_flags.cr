require "../../../src/sugar_orm"

@[Flags]
enum Perk
  Parking
  Lunch
end

struct Seat < SugarORM::Schema
  schema "seats" do
    field id : Int64, primary: true
    field perks : Perk
  end
end

Seat::Query.new.to_a
