require "./schemas"

Team.query.where(users: Profile.query).to_a
