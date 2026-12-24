require "../../../src/sugar_orm"

struct Member < SugarORM::Schema
  schema "members" do
    field id : Int64, primary: true
    field email : String
    field email_key : String, from: :email, &.downcase(:ascii)
  end
end

Member.create(email: "ann@acme.dev", email_key: "ann@acme.dev")
