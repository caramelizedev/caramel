require "./schemas"

User.query.page(10, by: :email, after: {5, 5_i64})
