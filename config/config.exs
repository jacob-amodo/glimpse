import Config

# Defaults live in the modules that read them (see Glimpse.Paths and
# Glimpse.Kinds). Only environment-specific overrides go here.
import_config "#{config_env()}.exs"
