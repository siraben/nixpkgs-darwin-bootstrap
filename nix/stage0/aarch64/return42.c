int bias;

int twice(int x) { return x + x; }

int main(int argc, char **argv)
{
    int i = 0;
    bias = 2;
    while (i < 20)
        i = i + 1;
    return twice(i) + bias + argc - 1;
}
