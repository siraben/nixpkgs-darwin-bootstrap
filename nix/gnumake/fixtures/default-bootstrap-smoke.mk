.RECIPEPREFIX := >
.PHONY: all serial parallel a b direct fail signal
all: serial parallel direct
serial:
>@printf '%s\n' '$(CURDIR)' > serial.out
parallel: a b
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
