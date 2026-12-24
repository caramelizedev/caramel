require "./schemas"

record Payload, kind : String do
  include JSON::Serializable
end

# Compiles; under -D caramel_check each containing on a field no GIN index holds is a warning.
struct Event < SugarORM::Schema
  schema "events" do
    field id : Int64, primary: true
    field payload : Payload, codec: SugarORM::JSONB(Payload)
    field extra : JSON::Any?, codec: SugarORM::JSONB(JSON::Any)
    index :extra, gin: true
  end
end

def searches
  Event.query.where(payload: containing({kind: "refund"})).to_a
  Event::Query.where(id: 1_i64, payload: not(containing({kind: "sale"}))).to_a
  Event.query.where(extra: containing({kind: "refund"})).to_a
  Event.query.where(id: 1_i64).to_a
end

searches
