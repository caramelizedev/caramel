require "../../../src/sugar_orm"

struct Login < SugarORM::Schema
  schema "logins" do
    field id : Int64, primary: true
    field email : String
    index :email, unique: true, where: "true; DROP TABLE logins"
  end
end

Login::Query.new.to_a
