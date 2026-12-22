require "./schemas"

Team.query.lock(:share, :nowait)
