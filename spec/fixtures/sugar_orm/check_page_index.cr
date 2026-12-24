require "./schemas"

# Compiles; under -D caramel_check each page by a field no index serves is a warning.
def pages
  Team.query.page(10, by: :created_at, direction: :desc)
  User.query.page(10, by: :email)
  Team.query.page(10, by: :name)
end

pages
