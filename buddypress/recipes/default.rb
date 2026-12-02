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

require 'aws-sdk-ec2'

log 'debug' do
  message 'Simian-debug: Start default.rb'
  level :info
end

# include_recipe 'buddypress::swap'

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

if (component_name == 'beta-comunidad-virtual-Wordpress-App-47f171')
  aws_ssm_parameter_store 'getDBReplicas' do
    path "/ApplyChefRecipes-Preset/#{component_name}/DB_REPLICAS"
    return_key 'DB_REPLICAS'
    action :get
  end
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

aws_ssm_parameter_store 'getNewRelicLicenseKey' do
  path "/ApplyChefRecipes-Preset/#{component_name}/NEW_RELIC_LICENSE_KEY"
  return_key "NEW_RELIC_LICENSE_KEY"
  with_decryption true
  ignore_failure true
end

ruby_block "define-app" do
  block do
    app = {
      'environment' => {
        'AWS_SMTP_USR' => node.run_state['AWS_SMTP_USR'],
        'AWS_SMTP_PSW' => node.run_state['AWS_SMTP_PSW'],
        'DB_HOST' => node.run_state['DB_HOST'],
        'DB_REPLICAS' => node.run_state['DB_REPLICAS'],
        'DB_NAME' => node.run_state['DB_NAME'],
        'DB_PASSWORD' => node.run_state['DB_PASSWORD'],
        'DB_USER' => node.run_state['DB_USER'],
        'SITE_URL' => node.run_state['SITE_URL'],
        'SSL_ENABLE' => node.run_state['SSL_ENABLE']
      }
    }
  end
end

ruby_block 'log_app' do
  block do
    Chef::Log.info("Variables de app definidas: #{app['environment'].keys.join(', ')}")
  end
  action :run
end

# 1. Installing some required packages
include_recipe 'apt::default'

# PHP comes from packages.sury.org (Ondřej Surý's own repository)
# instead of ppa:ondrej/php, which depends on Launchpad availability.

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

file '/etc/apt/sources.list.d/sury-php.list' do
  owner 'root'
  group 'root'
  mode '0644'
  content lazy { "deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ #{node['lsb']['codename']} main\n" }
end

execute 'update-repositories' do
  command 'apt-get update -y'
  user 'root'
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

include_recipe 'apache2::mod_php'
include_recipe 'apache2::mod_ssl'
include_recipe 'apache2::mod_expires'
include_recipe 'apache2::mod_ext_filter'

# Install php
log 'debug' do
  message 'Simian-debug: Install PHP'
  level :info
end

php_version = '8.3'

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

package 'Install PHP imagick' do
  package_name "php#{php_version}-imagick"
end

package 'Install PHP zip' do
  package_name "php#{php_version}-zip"
end

package 'Install PHP BCmath extension' do
  package_name "php#{php_version}-bcmath"
end

package 'Install PHP intl' do
  package_name "php#{php_version}-intl"
end

# PHP2Shell (CVE-2026-109618 / CVE-2026-109619)
php_patched_version = '8.3.36'

# 1. Install every package built from the php8.3 source in a single apt transaction,
#    since they depend on the exact same php8.3-common version. New instances get the
#    current sury.org build (>= 8.3.36); Chef no longer upgrades PHP on later runs.
package 'Install PHP packages' do
  package_name %W[
    php#{php_version} php#{php_version}-common php#{php_version}-cli
    php#{php_version}-opcache php#{php_version}-readline libapache2-mod-php#{php_version}
    php#{php_version}-curl php#{php_version}-mbstring php#{php_version}-mysql
    php#{php_version}-xml php#{php_version}-gd php#{php_version}-zip php#{php_version}-bcmath
    php#{php_version}-intl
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
    if installed.empty? || Gem::Version.new(installed) < Gem::Version.new(php_patched_version)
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

# Make sure PHP can read the vars
#if node['php']['version']=='7.0.4'
#  php_ver = '7.0'
#else
#  php_ver = node['php']['version']
#end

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

if (component_name == 'beta-externado-WordPress-4eddee')
  domains = 'beta.uexternado.edu.co'
end

if(component_name == 'Davidaclub-Prod-Davidaclub-Prod-a386d3')
  domains = 'davidaclub.com'
end

if (component_name == 'beta-comunidad-virtual-Wordpress-App-47f171')
  domains = 'beta-comunidadvirtual.uexternado.edu.co'
end

if (component_name == 'prod-comunidad-virtual-Wordpress-App-fc620f')
  domains = 'comunidadvirtual.uexternado.edu.co'
end

domains_array = domains.split(',')

# 4. We create the site
web_app 'wordpress' do
  template 'web_app.conf.erb'
  allow_override 'All'
  server_name domains_array.first
  server_port 80
  server_aliases domains_array.drop(1)
  docroot app_path
  multisite is_multisite
end

# 5. Last steps

execute 'systemctl-daemon-reload' do
  command '/bin/systemctl --system daemon-reload'
  user "root"
  action :run
end

# 6. Call the WordPress cron
cron 'wpcron' do
  minute '*/5'
  command "/usr/local/bin/wp cron event run --due-now --path=#{app_path} --allow-root --quiet"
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

directory '/etc/systemd/system/apache2.service.d' do
  owner 'root'
  group 'root'
  mode  '0755'
  action :create
end

file '/etc/systemd/system/apache2.service.d/99-restart.conf' do
  owner   'root'
  group   'root'
  mode    '0644'
  content <<~EOH
    # Gestionado por Chef: Reiniciar Apache2 si falla.
    [Service]
    Restart=on-failure
    RestartSec=5s
  EOH
  notifies :run, 'execute[systemd-daemon-reload]', :immediately
end

execute 'systemd-daemon-reload' do
  command '/bin/systemctl daemon-reload'
  action :nothing
end

service 'apache2' do
  supports status: true, restart: true, reload: true
  action [:enable, :start]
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
