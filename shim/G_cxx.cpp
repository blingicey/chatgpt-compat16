// Only for the paired libc++ make_exception_ptr call sites. In the newer
// ABI the first call precedes construction, the second follows it. Ask
// the installed runtime to initialize its own exception header by throwing
// and catching the completed object, as pre-C++11 runtimes normally do.
// No assumptions about __cxa_exception offsets or exception_ptr layout.
#include <exception>
#include <typeinfo>
#include <cstddef>

namespace {
using Destroy = void (*)(void *);
struct Pending {
    void *object;
    std::type_info *type;
    Destroy destroy;
};
// No heap allocation in noexcept code. The address is the lookup key,
// so nested exception construction works and a reused address replaces
// the stale entry if a previous copy constructor threw.
thread_local Pending pending[32];
thread_local unsigned cursor;
}

extern "C" void throw_native(void *, std::type_info *, Destroy)
    __asm__("___cxa_throw") __attribute__((noreturn));

extern "C" void *g16_primary(void *, std::type_info *, Destroy) noexcept
    __asm__("___cxa_init_primary_exception");
extern "C" void *g16_primary(void *object, std::type_info *type, Destroy destroy) noexcept {
    for (auto &entry : pending) {
        if (entry.object == object) {
            entry = {object, type, destroy};
            return nullptr;
        }
    }
    for (auto &entry : pending) {
        if (!entry.object) {
            entry = {object, type, destroy};
            return nullptr;
        }
    }
    pending[cursor++ % 32] = {object, type, destroy};
    return nullptr; // header result is discarded by make_exception_ptr
}

std::exception_ptr g16_from_native(void *) noexcept
    __asm__("__ZNSt13exception_ptr31__from_native_exception_pointerEPv");
std::exception_ptr g16_from_native(void *object) noexcept {
    if (object) {
        for (auto &entry : pending) {
            if (entry.object != object) continue;
            const auto current = entry;
            entry = {};
            try {
                throw_native(object, current.type, current.destroy);
            } catch (...) {
                return std::current_exception();
            }
        }
    }
    return {};
}
