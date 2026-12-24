require "./schemas"

record Payload, kind : String, retries : Int32 = 0 do
  include JSON::Serializable
end

struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
  end
end

Event.query.where(payload: containing(Payload.new(kind: "refund")))
