# Some Makefiles run ar by name even when configure accepts AR.
# Put the selected pair first in both places.
directory: ''
  export PATH="${directory}:$PATH"
  export AR=${directory}/ar RANLIB=${directory}/ranlib
''
