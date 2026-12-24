require "./schemas"

record Settings, theme : String do
  include JSON::Serializable
end

struct Panel < SugarORM::Schema
  schema "panels" do
    field id : Int64, primary: true
    field settings : Settings, codec: SugarORM::JSONB(Settings)
  end
end

Panel.query.page(10, by: :settings)
