require "./schemas"

struct Tag < SugarORM::Schema
  schema "tags" do
    field id : Int64, primary: true
    field label : String
    index :label, gin: true
  end
end

Tag.query.to_a
