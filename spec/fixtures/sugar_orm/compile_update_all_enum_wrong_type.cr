require "./schemas"

enum Stage
  Draft
  OnHold
end

struct Page < SugarORM::Schema
  schema "pages" do
    field id : Int64, primary: true
    field stage : Stage
    field due_on : SugarORM::Date?, codec: SugarORM::DateCodec
  end
end

Page.query.update_all(stage: Stage::Draft, due_on: nil)
Page.query.update_all(stage: "draft")
