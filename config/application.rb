require_relative "boot"
require "rails"
require "active_record/railtie"
require "active_job/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "rails/test_unit/railtie"

Bundler.require(*Rails.groups)

module DeletionDesk
  class Application < Rails::Application
    config.load_defaults 8.1
    config.eager_load = true
    config.active_job.queue_adapter = :solid_queue
    config.active_record.dump_schema_after_migration = false
    config.action_controller.wrap_parameters_by_default = false
    config.logger = ActiveSupport::Logger.new($stdout)
    config.log_level = :info
  end
end
