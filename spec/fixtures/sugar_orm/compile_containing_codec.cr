require "./schemas"

struct Deadline < SugarORM::Schema
  schema "deadlines" do
    field id : Int64, primary: true
    field due_on : SugarORM::Date, codec: SugarORM::DateCodec
  end
end

Deadline.query.where(due_on: containing({day: 1}))
