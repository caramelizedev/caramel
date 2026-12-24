require "./schemas"

record Payload, kind : String, tags : Array(String) do
  include JSON::Serializable
end

struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
  end
end

Event.query.where(payload: containing({knd: "refund"})).to_a
