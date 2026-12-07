# This recipe installs the base environment needed for a WordPress site.
# In summary, it:
#
# 1. Installs the minimum required packages, which are:
#     - Apache2 (v 2.4)
#     - PHP (v7)
#     - PHP's MySQL connector
#     - PHP GD for image manipulation
#     - Varnish (v4)
#
# 2. Makes sure the variables defined in the OpsWorks console are readable
#    in PHP.
#
# 3. Sets those same variables as ENV variables so we can use them on scripts
#    and other tasks.
#
# 4. Creates the Apache VirtualHost for the site. It uses the default template
#    which can be found in the `apache2` cookbook in this repo.
#
# 5. Configures caching with Varnish and W3TC.
#
# This is all it does. Other considerations (such as giving it EFS support
# for multi-server setups or installing a MySQL/MariaDB server for single
# server setups) should be done in other recipes.
#
# The actual deployment of the application code is done in the `deploy` recipe,
# since we don't need to build the entire environment with each deploy.
#
# There are some considerations that should be taken into account with this
# recipe:
#
# a) It is intended solely for Opsworks, not for local installations.
# b) It has only been tested with Ubuntu 16.04 LTS. It *should* work with other
#    operating systems, but it probably would take some additional work.
#
# — Ivan Vásquez (ivan@simian.co) / Jan 29, 2017

require 'aws-sdk-ec2'

log 'debug' do
  message 'Simian-debug: Start default.rb'
  level :info
end

# Start: Fix the timezone.
file '/etc/timezone' do
  content "America/Bogota\n"
  owner 'root'
  group 'root'
  mode '0644'
end

link '/etc/localtime' do
  to '/usr/share/zoneinfo/America/Bogota'
  owner 'root'
  group 'root'
end

execute 'update_timezone' do
  command 'dpkg-reconfigure -f noninteractive tzdata'
  action :run
  subscribes :run, 'file[/etc/timezone]', :immediately
end
# End: Fix the timezone.

# include_recipe 'wordpress::swap'

current_instance_id = node['ec2']['instance_id']
ec2_client = Aws::EC2::Client.new(region: 'us-west-2')
response = ec2_client.describe_instances(instance_ids: [current_instance_id])

response = ec2_client.describe_tags(filters: [
  { name: 'resource-id', values: [current_instance_id] }
])

component_name = nil

response.tags.each do |tag|
  if tag.key == 'aws:cloudformation:stack-name'
    component_name = tag.value
  end
end

app = {
  'environment' => {}
}

app_path = "/srv/wordpress"

aws_ssm_parameter_store 'getAwsSmtpUsr' do
  path "/ApplyChefRecipes-Preset/#{component_name}/AWS_SMTP_USR"
  return_key 'AWS_SMTP_USR'
  with_decryption true
  action :get
end

aws_ssm_parameter_store 'getAwsSmtpPsw' do
  path "/ApplyChefRecipes-Preset/#{component_name}/AWS_SMTP_PSW"
  return_key 'AWS_SMTP_PSW'
  with_decryption true
  action :get
end

aws_ssm_parameter_store 'getDBHost' do
  path "/ApplyChefRecipes-Preset/#{component_name}/DB_HOST"
  return_key 'DB_HOST'
  action :get
end

aws_ssm_parameter_store 'getDBName' do
  path "/ApplyChefRecipes-Preset/#{component_name}/DB_NAME"
  return_key 'DB_NAME'
  action :get
end

aws_ssm_parameter_store 'getDBPassword' do
  path "/ApplyChefRecipes-Preset/#{component_name}/DB_PASSWORD"
  return_key 'DB_PASSWORD'
  with_decryption true
  action :get
end

aws_ssm_parameter_store 'getDBUser' do
  path "/ApplyChefRecipes-Preset/#{component_name}/DB_USER"
  return_key 'DB_USER'
  with_decryption true
  action :get
end

aws_ssm_parameter_store 'getRSAPrivateKey' do
  path "/ApplyChefRecipes-Preset/#{component_name}/RSA_PRIVATE_KEY"
  return_key 'RSA_PRIVATE_KEY'
  with_decryption true
  action :get
end

aws_ssm_parameter_store 'getRSAPublicKey' do
  path "/ApplyChefRecipes-Preset/#{component_name}/RSA_PUBLIC_KEY"
  return_key 'RSA_PUBLIC_KEY'
  action :get
end

aws_ssm_parameter_store 'getSiteUrl' do
  path "/ApplyChefRecipes-Preset/#{component_name}/SITE_URL"
  return_key 'SITE_URL'
  action :get
end

aws_ssm_parameter_store 'getSSLEnable' do
  path "/ApplyChefRecipes-Preset/#{component_name}/SSL_ENABLE"
  return_key 'SSL_ENABLE'
  action :get
end

aws_ssm_parameter_store 'getVarnishErrorPage' do
  path "/ApplyChefRecipes-Preset/#{component_name}/VARNISH_ERROR_PAGE"
  return_key 'VARNISH_ERROR_PAGE'
  action :get
end

aws_ssm_parameter_store 'getNewRelicLicenseKey' do
  path "/ApplyChefRecipes-Preset/#{component_name}/NEW_RELIC_LICENSE_KEY"
  return_key "NEW_RELIC_LICENSE_KEY"
  with_decryption true
  ignore_failure true
end

aws_ssm_parameter_store 'getUecCacheInvalidatorToken' do
  path "/ApplyChefRecipes-Preset/#{component_name}/UEC_CACHE_INVALIDATOR_TOKEN"
  return_key 'UEC_CACHE_INVALIDATOR_TOKEN'
  with_decryption true
  ignore_failure true
  action :get
end

aws_ssm_parameter_store 'getUecMarkdownWebhookToken' do
  path "/ApplyChefRecipes-Preset/#{component_name}/UEC_MARKDOWN_WEBHOOK_TOKEN"
  return_key 'UEC_MARKDOWN_WEBHOOK_TOKEN'
  with_decryption true
  ignore_failure true
  action :get
end

ruby_block "define-app" do
  block do
    app = {
      'environment' => {
        'AWS_SMTP_USR' => node.run_state['AWS_SMTP_USR'],
        'AWS_SMTP_PSW' => node.run_state['AWS_SMTP_PSW'],
        'DB_HOST' => node.run_state['DB_HOST'],
        'DB_NAME' => node.run_state['DB_NAME'],
        'DB_PASSWORD' => node.run_state['DB_PASSWORD'],
        'DB_USER' => node.run_state['DB_USER'],
        'SITE_URL' => node.run_state['SITE_URL'],
        'SSL_ENABLE' => node.run_state['SSL_ENABLE'],
        'VARNISH_ERROR_PAGE' => node.run_state['VARNISH_ERROR_PAGE']
      }
    }

    # Optional parameter: only exported when it exists in Parameter Store
    uec_token = node.run_state['UEC_CACHE_INVALIDATOR_TOKEN'].to_s.strip
    app['environment']['UEC_CACHE_INVALIDATOR_TOKEN'] = uec_token unless uec_token.empty?

    uec_markdown_token = node.run_state['UEC_MARKDOWN_WEBHOOK_TOKEN'].to_s.strip
    app['environment']['UEC_MARKDOWN_WEBHOOK_TOKEN'] = uec_markdown_token unless uec_markdown_token.empty?
  end
end

ruby_block 'log_app' do
  block do
    Chef::Log.info("Variables de app definidas: #{app['environment'].keys.join(', ')}")
  end
  action :run
end

# On first boot unattended-upgrades or SSM associations may still hold the dpkg lock;
# make every apt-get wait for it instead of failing the bootstrap.
file '/etc/apt/apt.conf.d/90-dpkg-lock-timeout' do
  content "DPkg::Lock::Timeout \"600\";\n"
  owner 'root'
  group 'root'
  mode '0644'
end

# Installing some required packages
include_recipe 'apt::default'

# Apache and PHP come from packages.sury.org (Ondřej Surý's own repository)
# instead of ppa:ondrej/*, which depends on Launchpad availability.

remote_file '/tmp/debsuryorg-archive-keyring.deb' do
  source 'https://packages.sury.org/debsuryorg-archive-keyring.deb'
  retries 3
  retry_delay 10
  action :create
end

dpkg_package 'debsuryorg-archive-keyring' do
  source '/tmp/debsuryorg-archive-keyring.deb'
  action :install
end

%w[apache2 php].each do |sury_repo|
  file "/etc/apt/sources.list.d/sury-#{sury_repo}.list" do
    owner 'root'
    group 'root'
    mode '0644'
    content lazy { "deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/#{sury_repo}/ #{node['lsb']['codename']} main\n" }
  end
end

execute "update-repositories" do
  command "apt-get update -y"
  user "root"
  action :run
end

# Fresh instances start from the AMI with whatever system packages it shipped (python3.12,
# jq, openssl, kernel...), which Inspector flags. Bring them up to date once, before
# Apache/PHP are installed. The guard skips instances that already run Apache, so a deploy
# or configure run on a live instance never upgrades packages under production traffic.
execute 'system-upgrade' do
  command 'apt-get upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold'
  environment('DEBIAN_FRONTEND' => 'noninteractive')
  user 'root'
  timeout 1800
  not_if 'dpkg -s apache2 >/dev/null 2>&1'
  action :run
end

package 'apache2' do
  action :install
end

php_version = '8.4'
node.default['apache']['mod_php']['version'] = php_version
include_recipe 'apache2::mod_php'
include_recipe 'apache2::mod_ssl'
include_recipe 'apache2::mod_expires'
include_recipe 'apache2::mod_ext_filter'

# Install php
log 'debug' do
  message 'Simian-debug: Install PHP'
  level :info
end

package 'Install PHP' do
  package_name "php#{php_version}"
end

package 'Install PHP cURL' do
  package_name "php#{php_version}-curl"
end

package 'Install PHP mbstring' do
  package_name "php#{php_version}-mbstring"
end

package 'Install PHP mysql' do
  package_name "php#{php_version}-mysqli"
end

package 'Install PHP xml' do
  package_name "php#{php_version}-xml"
end

package 'Install PHP gd' do
  package_name "php#{php_version}-gd"
end

package 'Memcached' do
  package_name "php#{php_version}-memcached"
end

# ImageMagick lives in Ubuntu's universe component, so on 22.04 and 24.04 its security
# fixes only ship through Ubuntu Pro (ESM). It is not installed: WordPress and plugins
# fall back to GD; PDF thumbnails and HEIC processing are lost.
# The library packages were renamed for the 64-bit time_t transition in 24.04.
magick_lib_suffix = node['platform_version'].to_f >= 24.04 ? '7t64' : '6'

package 'Remove PHP imagick and ImageMagick' do
  package_name %W[
    php#{php_version}-imagick
    libmagickwand-6.q16-#{magick_lib_suffix}
    libmagickcore-6.q16-#{magick_lib_suffix}
    imagemagick-6-common
  ]
  action :purge
  notifies :restart, 'service[apache2]', :delayed
end

package 'Install PHP zip' do
  package_name "php#{php_version}-zip"
end

package 'Install PHP BCmath extension' do
  package_name "php#{php_version}-bcmath"
end

# PHP2Shell (CVE-2026-109618 / CVE-2026-109619)
# Minimum patched build per PHP branch; the check is skipped for branches not listed.
php_patched_versions = { '8.3' => '8.3.36' }
php_patched_version = php_patched_versions[php_version]

# 1. Install every package built from the php8.x source in a single apt transaction,
#    since they depend on the exact same php8.x-common version. New instances get the
#    current sury.org build (>= the patched build); Chef no longer upgrades PHP on later runs.
package 'Install PHP packages' do
  package_name %W[
    php#{php_version} php#{php_version}-common php#{php_version}-cli
    php#{php_version}-opcache php#{php_version}-readline libapache2-mod-php#{php_version}
    php#{php_version}-curl php#{php_version}-mbstring php#{php_version}-mysql
    php#{php_version}-xml php#{php_version}-gd php#{php_version}-zip php#{php_version}-bcmath
  ]
  action :install
  notifies :restart, 'service[apache2]', :delayed
end

# 2. Permanent hardening, kept regardless of the installed PHP version.
file "/etc/php/#{php_version}/apache2/conf.d/99-php2shell-mitigation.ini" do
  content "; PHP2Shell hardening - keep regardless of the PHP version\nsession.upload_progress.enabled = 0\n"
  owner 'root'
  group 'root'
  mode '0644'
  notifies :restart, 'service[apache2]', :delayed
end

# 3. Warn (do not fail) while the patched build is not installed, so new instances still boot.
ruby_block 'php2shell-version-check' do
  block do
    installed = shell_out("dpkg-query -W -f='${Version}' libapache2-mod-php#{php_version}").stdout.split('-').first.to_s
    if php_patched_version && (installed.empty? || Gem::Version.new(installed) < Gem::Version.new(php_patched_version))
      Chef::Log.warn("PHP2Shell: libapache2-mod-php#{php_version} #{installed} is vulnerable, needs >= #{php_patched_version}")
    end
  end
end

package 'varnish' do
  package_name 'varnish'
end

package 'htop' do
  package_name 'htop'
end

remote_file '/usr/local/bin/wp' do
  source 'https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar'
  mode '0755'
  owner 'root'
  group 'root'
end

# 2. Set the environment variables for PHP
ruby_block "insert_env_vars" do
  block do
    file = Chef::Util::FileEdit.new('/etc/apache2/envvars')
    app['environment'].each do |key, value|
      Chef::Log.info("Setting apache envvar #{key}")
      file.search_file_replace_line /^export #{key}\=/, "export #{key}=\"#{value}\""
      file.insert_line_if_no_match /^export #{key}\=/, "export #{key}=\"#{value}\""
      file.write_file
    end
  end
end

ruby_block "php_env_vars" do
  block do
    file = Chef::Util::FileEdit.new("/etc/php/#{php_version}/apache2/php.ini")
    Chef::Log.info("Setting the variable order for PHP")
    file.search_file_replace_line /^variables_order =/, "variables_order = \"EGPCS\""
    file.write_file
  end
end

# 3. map the environment_variables node to ENV variables
ruby_block "insert_env_vars" do
  block do
    file = Chef::Util::FileEdit.new('/etc/environment')
    app['environment'].each do |key, value|
      Chef::Log.info("Setting ENV variable #{key}")
      file.search_file_replace_line /^#{key}\=/, "#{key}=\"#{value}\""
      file.insert_line_if_no_match /^#{key}\=/, "#{key}=\"#{value}\""
      file.write_file
    end
  end
end

# source the file so we can use it right away if needed
bash "update_env_vars" do
  user "root"
  code <<-EOS
  source /etc/environment
  EOS
end

domains = ''
is_multisite = 'no'

if (component_name == 'beta-salud-total-Wordpress-App-1776c2')
  domains = 'beta.saludtotal.com.co'
end

if (component_name == 'prod-salud-total-Wordpress-App-8926e3')
  domains = 'saludtotal.com.co'
end

if (component_name == 'beta-externado-WordPress-4eddee')
  domains = 'beta.uexternado.edu.co'
end

if (component_name == 'prod-uexternado-WordPress-154665')
  domains = 'www.uexternado.edu.co'
end

if (component_name == 'beta-subsitios-WordPress-28579b')
  domains = 'multisite.simianlab.co'
  is_multisite = 'yes'
end

if (component_name == 'prod-subsitios-subsitios-prod-28c523')
  domains = 'multisite.uexternado.edu.co'
  is_multisite = 'yes'
end

domains_array = domains.split(',')

# 4. We create the site
web_app 'wordpress' do
  template 'web_app.conf.erb'
  allow_override 'All'
  server_name domains_array.first
  server_port 8080
  server_aliases domains_array.drop(1)
  docroot app_path
  multisite is_multisite
  # Same order as mod_dir's default minus index.cgi/index.pl: probing them on
  # every directory request logged "AH01797 client denied" errors
  directory_index %w(index.html index.php index.xhtml index.htm)
end

# 5. We configure caching

# first off, Varnish (with custom error page if present)
error_page = ""

ruby_block "set_varnish_error_page" do
  block do
    if app['environment']['VARNISH_ERROR_PAGE']
      error_page = "/srv/wordpress/#{app['environment']['VARNISH_ERROR_PAGE']}"
    else
      Chef::Log.info('VARNISH_ERROR_PAGE variable not set, skipping step.')
    end
  end
  action :run
end

# define a CORS header
cors = ""

ruby_block "set_cors_header" do
  block do
    if app['environment']['CORS']
      cors = "#{app['environment']['CORS']}"
    else
      Chef::Log.info('CORS variable not set, skipping step.')
    end
  end
  action :run
end

# Add a long max-age header if present
browser_cache = ""

ruby_block "set_long_browser_cache" do
  block do
    if app['environment']['LONG_BROWSER_CACHE']
      browser_cache = "#{app['environment']['LONG_BROWSER_CACHE']}"
    else
      Chef::Log.info('LONG_BROWSER_CACHE variable not set, skipping step.')
    end
  end
  action :run
end

# Add url exclusions if exists
url_exclusions = ""

ruby_block "set_varnish_url_exclusions" do
  block do
    if app['environment']['VARNISH_URL_EXCLUSIONS']
      string_url_exclusions = "#{app['environment']['VARNISH_URL_EXCLUSIONS']}"
      url_exclusions = string_url_exclusions.split(",")
    else
      Chef::Log.info('VARNISH_URL_EXCLUSIONS variable not set, skipping step.')
    end
  end
  action :run
end

# Add host exclusions if exists
host_exclusions = ""

ruby_block "set_varnish_host_exclusions" do
  block do
    if app['environment']['VARNISH_HOST_EXCLUSIONS']
      string_host_exclusions = "#{app['environment']['VARNISH_HOST_EXCLUSIONS']}"
      host_exclusions = string_host_exclusions.split(",")
    else
      Chef::Log.info('VARNISH_HOST_EXCLUSIONS variable not set, skipping step.')
    end
  end
  action :run
end

service 'varnish' do
  supports [:restart, :start, :stop]
  action [:nothing]
end

varnish_variables = {
  errorpage: error_page,
  cors: cors,
  browser_cache: browser_cache,
  url_exclusions: url_exclusions,
  host_exclusions: host_exclusions
}

ruby_block 'log_app' do
  block do
    Chef::Log.info("El valor de varnish_variables es: #{varnish_variables}")
  end
  action :run
end

template '/etc/varnish/default.vcl' do
  source 'default.vcl.erb'
  variables(varnish_variables)
end

template '/etc/systemd/system/varnish.service' do
  source 'varnish.service.erb'
  # Restart= and OOMScoreAdjust= only apply after daemon-reload (below) and a restart
  notifies :restart, 'service[varnish]', :delayed
end

template '/etc/systemd/system/varnishlog.service' do
  source 'varnishlog.service.erb'
end

template '/etc/systemd/system/varnishncsa.service' do
  source 'varnishncsa.service.erb'
end

template '/etc/default/varnish' do
  source 'varnish.erb'
  notifies :restart, 'service[varnish]', :delayed
end

execute "disable varnish log" do
  command "ln -sf /dev/null /var/log/varnish/varnish.log"
  user "root"
  action :run
end

execute "disable varnishncsa log" do
  command "ln -sf /dev/null /var/log/varnish/varnishncsa.log"
  user "root"
  action :run
end

execute 'systemctl-daemon-reload' do
  command '/bin/systemctl --system daemon-reload'
  user "root"
  action :run
end

# 6. Call the WordPress cron
if is_multisite != 'yes'
  cron 'wpcron' do
    minute '*/15'
    user 'www-data'
    command "/usr/local/bin/wp cron event run --due-now --path=#{app_path} --quiet"
  end
end

#7
execute "mkdir ~/.ssh/" do
  command "mkdir ~/.ssh/"
  action :run
end

file "/root/.ssh/id_rsa" do
  content lazy {node.run_state['RSA_PRIVATE_KEY']}
  sensitive true
end

execute "change permissions to key" do
  command "chmod 600 /root/.ssh/id_rsa"
  action :run
end

file "/root/.ssh/id_rsa.pub" do
  content lazy {node.run_state['RSA_PUBLIC_KEY']}
  sensitive true
end

execute "change permissions to key" do
  command "chmod 644 /root/.ssh/id_rsa.pub"
  action :run
end

execute "known hosts" do
  command "ssh-keyscan github.com >> /root/.ssh/known_hosts"
  action :run
end

log 'debug' do
  message 'Simian-debug: Install agent for New Relic'
  level :info
end

directory '/etc/apt/keyrings' do
  owner 'root'
  group 'root'
  mode '0755'
  action :create
end

remote_file '/tmp/newrelic-infra.gpg.download' do
  source 'https://download.newrelic.com/infrastructure_agent/gpg/newrelic-infra.gpg'
  action :create
end

# gpg --dearmor is a pure format conversion that does not invoke gpg-agent.
# Chef 18's apt_repository uses gpg --import which tries to start gpg-agent;
# gpg-agent fails in SSM headless environments (no systemd user session).
execute 'install newrelic gpg key' do
  command 'gpg --batch --no-tty --dearmor < /tmp/newrelic-infra.gpg.download > /etc/apt/keyrings/newrelic-infra.gpg'
  creates '/etc/apt/keyrings/newrelic-infra.gpg'
end

file '/etc/apt/sources.list.d/newrelic-infra.list' do
  owner 'root'
  group 'root'
  mode '0644'
  content lazy { "deb [signed-by=/etc/apt/keyrings/newrelic-infra.gpg] https://download.newrelic.com/infrastructure_agent/linux/apt #{node['lsb']['codename']} main\n" }
end

execute 'apt-get update newrelic' do
  command 'apt-get update -o Dir::Etc::sourcelist="sources.list.d/newrelic-infra.list" -o Dir::Etc::sourcelistd="/dev/null" -o APT::Get::List-Cleanup="0"'
  action :run
end

package 'newrelic-infra'

file '/etc/newrelic-infra/logging.d/wordpress-logs.yml' do
  owner 'root'
  group 'root'
  mode '0644'
  content <<~EOF
    logs:
      - name: apache-access
        file: /var/log/apache2/wordpress-access.log
        attributes:
          domain: #{domains}
          logtype: apache
      - name: apache-error
        file: /var/log/apache2/wordpress-error.log
        attributes:
          domain: #{domains}
          logtype: apache_error
  EOF
  only_if { !node.run_state['NEW_RELIC_LICENSE_KEY'].to_s.strip.empty? }
  notifies :restart, 'service[newrelic-infra]', :delayed
end

file '/etc/newrelic-infra.yml' do
  content lazy {
    <<~EOF
      license_key: #{node.run_state['NEW_RELIC_LICENSE_KEY'].to_s.strip}
      log_forwarding: false
      docker_enabled: false
      enable_process_metrics: true
      include_matching_metrics:
        process.name:
          - regex "^(apache2|varnish|varnishd|cache-main|varnishncsa|newrelic-infra|fluent-bit)$"
      custom_attributes:
        domain: #{domains}
    EOF
  }
  sensitive true
  only_if { !node.run_state['NEW_RELIC_LICENSE_KEY'].to_s.strip.empty? }
  notifies :restart, 'service[newrelic-infra]', :delayed
end

service 'newrelic-infra' do
  action [:enable, :start]
  only_if { !node.run_state['NEW_RELIC_LICENSE_KEY'].to_s.strip.empty? }
end

log 'debug' do
  message 'Simian-debug: End default.rb'
  level :info
end
