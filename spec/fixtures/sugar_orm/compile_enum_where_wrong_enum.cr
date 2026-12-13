require "../../../src/sugar_orm"

enum Stage
  Draft
  Live
end

enum Colour
  Red
end

struct Page < SugarORM::Schema
  schema "pages" do
    field id : Int64, primary: true
    field stage : Stage
  end
end

Page::Query.where(stage: Stage::Live).to_a
Page::Query.where(stage: Colour::Red).to_a
