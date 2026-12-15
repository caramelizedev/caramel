require "./schemas"

Team.query.where(seats: 3).or(User.query.where(email: "a@b.c")).to_a
