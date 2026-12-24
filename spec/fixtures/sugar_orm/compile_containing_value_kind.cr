require "./schemas"

record Payload, kind : String, retries : Int32 do
  include JSON::Serializable

  @[JSON::Field(key: "type")]
  @kind : String
end

struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
  end
end

Event.query.where(payload: not(containing({type: "refund", retries: "two"}))).to_a
