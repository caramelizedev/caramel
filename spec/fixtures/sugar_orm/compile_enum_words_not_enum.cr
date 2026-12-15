require "../../../src/sugar_orm"

struct Page < SugarORM::Schema
  schema "pages" do
    field id : Int64, primary: true
    field stage : String, words: {draft: "draft"}
  end
end

Page::Query.new.to_a
