# GUI tests open real windows (`mix test --only gui`); keychain tests use the
# login Keychain (`mix test --only keychain`).
ExUnit.start(exclude: [:gui, :keychain])
