require "./schemas"

Team.query.where(name: containing({first: "A"}))
