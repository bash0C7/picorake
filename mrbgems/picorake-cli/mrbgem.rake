MRuby::Gem::Specification.new('picorake-cli') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'picorake command line'

  spec.add_dependency 'picorake', gemdir: "#{dir}/../picorake"
  spec.add_dependency 'picoruby-env'
end
