require "./schemas"

Team.query.where(users: User.query.preload(:team)).to_a
