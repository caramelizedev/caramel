require "./schemas"

class User::Signup < SugarORM::Changeset(User)
  param email : String
  param team_id : Int64

  def validate(cs)
    cs.foreign_key_constraint(:team_id)
  end
end

User::Signup.new(email: "ann@acme.dev", team_id: 1_i64)
