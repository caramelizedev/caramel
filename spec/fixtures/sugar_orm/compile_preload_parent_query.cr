require "./schemas"

Team.query.preload(:owner, User.query.where(email: "a@b.c")).to_a
