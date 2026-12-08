import Config

# Defaults live in the modules that read them (see ClaudeDisplay.Paths and
# ClaudeDisplay.Glimpses). Only environment-specific overrides go here.
import_config "#{config_env()}.exs"
