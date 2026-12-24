require "./schemas"

record Payload, kind : String do
  include JSON::Serializable
end

struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
    index :payload, gin: true, unique: true
  end
end

Event.query.to_a
