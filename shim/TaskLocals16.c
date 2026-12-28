// Task-local values set inside the body of a task group.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/TaskLocalValues.c at 45d16b3 (GPL-3.0).
// Changes: names of our own, which the apps are pointed to (see Redirect16.swift); on a system whose task layout is not
// recognized everything stays with the runtime; the values are let go when the task has no group left.
//
// A task started there refers to the values its parent has at that moment. iOS 16's runtime frees them at the end of their
// scope, which the task may outlive. So its TaskLocal.withValue ends the app inside a group ("detected illegal task-local
// value binding"), and programs of newer compilers, which add and remove the value themselves, read freed memory instead.
// Later versions of iOS allow it. Here such a value gets memory of its own, which is kept until the task's outermost group
// has ended, and with it every task started in one. All others stay with the runtime.
#include <os/lock.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define SWIFT __attribute__((swiftcall))
extern void *swift_task_getCurrent(void) SWIFT;
extern bool swift_task_hasTaskGroupStatusRecord(void) SWIFT;
extern void swift_task_localValuePush(const void *key, void *value, const uintptr_t *type) SWIFT;
extern void swift_task_localValuePop(void) SWIFT;
extern const uintptr_t integerType[] __asm__("_$sSiN");

typedef struct { uintptr_t next; const void *key; const uintptr_t *type; } Item;      // TaskLocal::Item; the value follows
static const uint64_t kOurs = 0x6363313654617376;       // before an item; the runtime's allocator has a pointer there
typedef struct Note { struct Note *next; void *task; uint64_t mark, pad; } Note;                 // directly before our items
_Static_assert(sizeof(Note) - offsetof(Note, mark) == 16, "the mark is two words before the item");

// Where the current task keeps the first item of its list, or NULL. The place is private to the runtime, so it is looked
// for once: the word of the task that changes to the new item when the runtime adds one.
static uintptr_t *listHead(void) {
    enum { WORDS = 28 };                    // a task of Swift 5.7 or 5.8 is not smaller than this
    static _Atomic size_t known;
    uintptr_t *task = swift_task_getCurrent();
    if (!task) return NULL;
    size_t at = atomic_load(&known);
    if (at) return task + at;
    static const char key;
    uintptr_t before[WORDS], value = 0;
    memcpy(before, task, sizeof before);
    swift_task_localValuePush(&key, &value, integerType);
    for (size_t i = 2; i < WORDS && !at; i++) {
        // The task's allocator notes the new memory too, as a pointer to what is before the item: both can be read.
        const Item *item = (const Item *)task[i];
        if (task[i] != before[i] && task[i] > 0x100000000 && !(task[i] & 7) && item->key == &key &&
            item->type == integerType) at = i;
    }
    swift_task_localValuePop();
    if (at) atomic_store(&known, at);
    return at ? task + at : NULL;
}

bool cc16_in_task_group(void) { return swift_task_getCurrent() && swift_task_hasTaskGroupStatusRecord(); }

static size_t aligned(size_t size, size_t mask) { return (size + mask) & ~mask; }
static size_t alignMask(const uintptr_t *type) { return ((const uintptr_t *)type[-1])[10] & 0xff; }
static void *valueOf(Item *item) { return (char *)item + aligned(sizeof(Item), alignMask(item->type)); }

// Items whose scope has ended. Tasks started in it may still go through them.
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static Note *ended;

// `value` is handed over.
__attribute__((visibility("default"))) SWIFT void cc16_localPush(const void *key, void *value, const uintptr_t *type) {
    uintptr_t *head = cc16_in_task_group() ? listHead() : NULL;
    if (!head) { swift_task_localValuePush(key, value, type); return; }
    const uintptr_t *witnesses = (const uintptr_t *)type[-1];               // destroy at 1, take at 4, size at 8, flags at 10
    const size_t mask = alignMask(type), offset = aligned(sizeof(Item), mask), room = aligned(sizeof(Note), mask);
    char *memory;
    if (posix_memalign((void **)&memory, mask + 1 > 16 ? mask + 1 : 16, room + offset + witnesses[8])) abort();
    Item *item = (Item *)(memory + room);
    ((Note *)item)[-1] = (Note){NULL, swift_task_getCurrent(), kOurs, 0};
    *item = (Item){*head, key, type};
    ((void *(*)(void *, void *, const void *))witnesses[4])(valueOf(item), value, type);
    *head = (uintptr_t)item;
}

__attribute__((visibility("default"))) SWIFT void cc16_localPop(void) {
    uintptr_t *head = swift_task_getCurrent() ? listHead() : NULL;
    if (!head || !*head || ((const Note *)*head)[-1].mark != kOurs) { swift_task_localValuePop(); return; }
    Item *item = (Item *)*head;
    *head = item->next;
    Note *note = (Note *)item - 1;
    os_unfair_lock_lock(&lock);
    note->next = ended; ended = note;
    os_unfair_lock_unlock(&lock);
}

// After a group of the current task has ended. A group waits for its tasks, so without another one around it nothing goes
// through this task's items any more. (What is left of a task that is gone may go with a later one at the same address.)
void cc16_group_ended(void) {
    void *task = swift_task_getCurrent();
    if (!task || swift_task_hasTaskGroupStatusRecord()) return;
    Note *mine = NULL;
    os_unfair_lock_lock(&lock);
    for (Note **at = &ended; *at; ) {
        Note *note = *at;
        if (note->task == task) { *at = note->next; note->next = mine; mine = note; } else at = &note->next;
    }
    os_unfair_lock_unlock(&lock);
    while (mine) {
        Item *item = (Item *)(mine + 1);
        const uintptr_t *type = item->type;
        mine = mine->next;
        ((void (*)(void *, const void *))((const uintptr_t *)type[-1])[1])(valueOf(item), type);
        free((char *)item - aligned(sizeof(Note), alignMask(type)));
    }
}

extern void swift_taskGroup_destroy(void *group) SWIFT;
__attribute__((visibility("default"))) SWIFT void cc16_groupDestroy(void *group) {
    swift_taskGroup_destroy(group);
    cc16_group_ended();
}
