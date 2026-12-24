require "../../../src/sugar_orm"

struct Member < SugarORM::Schema
  schema "members" do
    field id : Int64, primary: true
    field email : String
    field email_key : String, from: :email, &.downcase(:ascii)
  end
end

class Member::Rekey < SugarORM::Changeset(Member)
  param email_key : String
end
