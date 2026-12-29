.RECIPEPREFIX := >
.PHONY: all serial parallel children a b direct fail signal
all: serial parallel direct
serial:
>@printf '%s\n' '$(CURDIR)' > serial.out
# Recursive Make must join the parent's jobserver. Inheriting -j2 alone
# would multiply the number of compiler processes at each level.
parallel:
>@$(MAKE) -f bootstrap-smoke.mk children
children: a b
>@test -n '$(filter --jobserver-auth=%,$(MAKEFLAGS))'
>@cat a.out b.out > parallel.out
a:
>@printf 'a\n' > a.out
b:
>@printf 'b\n' > b.out
direct:
>@bootstrap-path-check
fail:
>@exit 23
signal:
>@exec /bin/sh -c 'kill -TERM $$$$'
