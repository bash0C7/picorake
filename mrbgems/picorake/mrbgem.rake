MRuby::Gem::Specification.new('picorake') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'Rakefile-compatible task library for PicoRuby'

  spec.add_dependency 'picoruby-time'
  if build.picoruby?
    spec.add_dependency 'mruby-string-ext', gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-string-ext"
  end
end
