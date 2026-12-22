require "./schemas"

struct Seat < SugarORM::Schema
  schema "seats" do
    field id : Int64, primary: true
    belongs_to team : Team
    belongs_to user : User
  end
end

class Seat::Assign < SugarORM::Changeset(Seat)
  param team_id : Int64

  def validate(cs)
    cs.foreign_key_constraint(:user_id, "names no user")
  end
end

Seat::Assign.new(team_id: 1_i64)
