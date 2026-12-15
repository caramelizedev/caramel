require "./schemas"

Team.query.where(seats: 3).or(Team.query.preload(:users).where(archived: true)).to_a
