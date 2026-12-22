require "./schemas"

struct LineItem < SugarORM::Schema
  schema "customer_subscription_line_items" do
    field id : Int64, primary: true
    field sku : String
    field deleted_at : Time?
    index :sku, unique: true, where: "deleted_at IS NULL"
  end
end
