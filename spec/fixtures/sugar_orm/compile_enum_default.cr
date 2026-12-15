require "../../../src/sugar_orm"

enum Stage
  Draft
  Live
end

struct Page < SugarORM::Schema
  schema "pages" do
    field id : Int64, primary: true
    field stage : Stage = Stage::Draft
  end
end

Page::Query.new.to_a
