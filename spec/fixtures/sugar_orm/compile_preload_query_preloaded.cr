require "./schemas"

Team.query.preload(:users, User.query.preload(:team)).to_a
