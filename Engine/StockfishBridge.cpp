// Runs Stockfish (GPLv3, https://stockfishchess.org) inside the app process.
// std::cin / std::cout are redirected to in-memory buffers so the stock UCI loop can be reused unchanged.

#include "StockfishBridge.h"

#include <pthread.h>

#include <condition_variable>
#include <deque>
#include <iostream>
#include <mutex>
#include <streambuf>
#include <string>

#include "../third_party/stockfish/src/bitboard.h"
#include "../third_party/stockfish/src/position.h"
#include "../third_party/stockfish/src/tune.h"
#include "../third_party/stockfish/src/uci.h"

namespace {

/// Blocking input buffer fed by sf_send().
class CommandInput final : public std::streambuf {
   public:
    void push(const std::string& command) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            for (char c : command) queue_.push_back(c);
            queue_.push_back('\n');
        }
        ready_.notify_one();
    }

   protected:
    int_type underflow() override {
        std::unique_lock<std::mutex> lock(mutex_);
        ready_.wait(lock, [this] { return !queue_.empty(); });
        current_ = queue_.front();
        queue_.pop_front();
        setg(&current_, &current_, &current_ + 1);
        return traits_type::to_int_type(current_);
    }

   private:
    std::mutex mutex_;
    std::condition_variable ready_;
    std::deque<char> queue_;
    char current_ = 0;
};

/// Output buffer that hands complete lines to a callback.
class LineOutput final : public std::streambuf {
   public:
    explicit LineOutput(void (*onLine)(const char*)) : onLine_(onLine) {}

   protected:
    int_type overflow(int_type c) override {
        if (traits_type::eq_int_type(c, traits_type::eof())) return traits_type::not_eof(c);
        char ch = traits_type::to_char_type(c);
        if (ch == '\n') {
            onLine_(line_.c_str());
            line_.clear();
        } else {
            line_.push_back(ch);
        }
        return c;
    }

    std::streamsize xsputn(const char* s, std::streamsize n) override {
        for (std::streamsize i = 0; i < n; ++i) overflow(traits_type::to_int_type(s[i]));
        return n;
    }

   private:
    std::string line_;
    void (*onLine_)(const char*);
};

CommandInput* gInput = nullptr;
std::string* gFakeExecutable = nullptr;

void* runEngine(void*) {
    using namespace Stockfish;
    Bitboards::init();
    Position::init();
    // argv[0] points into the resource directory so Stockfish finds the default .nnue files next to it.
    char* argv[] = {gFakeExecutable->data(), nullptr};
    UCIEngine uci(1, argv);
    Tune::init(uci.engine_options());
    uci.loop();
    return nullptr;
}

}  // namespace

extern "C" void sf_start(const char* resourceDirectory, void (*onLine)(const char*)) {
    static std::once_flag once;
    std::call_once(once, [&] {
        gInput = new CommandInput();
        gFakeExecutable = new std::string(std::string(resourceDirectory) + "/stockfish");
        std::cin.rdbuf(gInput);
        std::cout.rdbuf(new LineOutput(onLine));

        pthread_attr_t attr;
        pthread_attr_init(&attr);
        pthread_attr_setstacksize(&attr, 8 * 1024 * 1024);
        pthread_t thread;
        pthread_create(&thread, &attr, runEngine, nullptr);
        pthread_detach(thread);
        pthread_attr_destroy(&attr);
    });
}

extern "C" void sf_send(const char* command) {
    if (gInput) gInput->push(command);
}
