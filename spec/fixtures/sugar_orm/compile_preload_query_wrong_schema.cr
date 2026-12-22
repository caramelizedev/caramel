require "./schemas"

Team.query.preload(:users, Profile.query).to_a
