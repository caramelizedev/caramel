require "../../../src/sugar_orm"

enum Stage
  Draft
  OnHold
end

struct Page < SugarORM::Schema
  schema "pages" do
    field id : Int64, primary: true
    field stage : Stage, words: {on_hold: "on hold"}
  end
end

Page::Query.new.to_a
