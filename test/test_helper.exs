# GUI tests open real windows; run them with `mix test --only gui`.
ExUnit.start(exclude: [:gui])
