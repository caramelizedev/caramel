require "./schemas"

class User::Rename < SugarORM::Changeset(User)
  param email : String

  def validate(cs)
    cs.foreign_key_constraint(:team_id, "names no team")
  end
end

User::Rename.new(email: "ann@acme.dev")
