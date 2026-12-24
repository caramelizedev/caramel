require "../../../src/sugar_orm"

struct Member < SugarORM::Schema
  schema "members" do
    field id : Int64, primary: true
    field email : String
    field email_key : String, from: :emial, &.downcase(:ascii)
  end
end

Member::Query.new.to_a
