MRuby::Build.new do |conf|
  conf.toolchain :gcc

  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "PICORB_DEBUG"
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"
  conf.cc.defines << "HEAP_SIZE=#{64 * 1024 * 1024}"

  conf.picoruby

  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gem core: 'picoruby-bin-picoruby'
  conf.gem core: 'picoruby-picotest'

  conf.gem gemdir: File.expand_path("../mrbgems/picorake-bin", __dir__)
end

MRuby::Build.new("femtoruby") do |conf|
  conf.toolchain :gcc

  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "PICORB_INT64"
  conf.cc.defines << "MRBC_TICK_UNIT=4"
  conf.cc.defines << "MRBC_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "MRBC_USE_STRING_UTF8"
  conf.cc.defines << "MAX_SYMBOLS_COUNT=2000"

  conf.femtoruby

  conf.gembox "minimum"
  conf.gem core: "picoruby-machine"
  conf.gem core: "picoruby-time"
  conf.gem core: "picoruby-picotest"
end
