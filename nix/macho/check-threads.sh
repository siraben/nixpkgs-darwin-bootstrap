# shellcheck shell=bash
# Exercise both the thread library and the SDK types exposed to clients.
# A compiler configured for single-threaded libgcc will omit std::thread.
: "${out:?}"
cat > threads.cc << 'EOF_CXX'
#include <atomic>
#include <condition_variable>
#include <filesystem>
#include <mutex>
#include <thread>

std::mutex lock;
std::condition_variable ready;
std::atomic<int> answer{0};

static void worker()
{
    std::lock_guard<std::mutex> guard(lock);
    answer = 42;
    ready.notify_one();
}

int main()
{
    std::thread child(worker);
    std::unique_lock<std::mutex> guard(lock);
    ready.wait(guard, [] { return answer != 0; });
    guard.unlock();
    child.join();
    return answer != 42 || !std::filesystem::exists("threads.cc");
}
EOF_CXX
"$out/bin/g++" -std=gnu++17 -pthread threads.cc -o threads
./threads
