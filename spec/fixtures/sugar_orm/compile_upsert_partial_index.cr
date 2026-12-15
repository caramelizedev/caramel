require "../../../src/sugar_orm"

struct Login < SugarORM::Schema
  schema "logins" do
    field id : Int64, primary: true
    field email : String
    field visits : Int32 = 0
    index :email, unique: true, where: "visits > 0"
  end
end

class Login::Visit < SugarORM::Changeset(Login)
  param email : String
  param visits : Int32
  upsert on: :email, update: [:visits]
end

Login::Query.new.to_a
