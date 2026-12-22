// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DyyinArchivePolicy_h
#define DyyinArchivePolicy_h
#include <stdbool.h>
#include <string.h>

static inline bool DyyinArchiveIDPresent(const char *value) {
    return value && value[0] && strcmp(value, "0") != 0;
}
static inline bool DyyinArchiveSameID(const char *left, const char *right) {
    return DyyinArchiveIDPresent(left) && DyyinArchiveIDPresent(right) && strcmp(left, right) == 0;
}
static inline bool DyyinArchiveMediaSelectable(const char *messageKind, const char *candidateKind,
    bool directMessage, bool cover, bool shared) {
    if (!directMessage) return true;
    return DyyinArchiveSameID(messageKind, candidateKind) && !cover && !shared;
}
static inline bool DyyinArchiveIdentityMatches(const char *account, const char *currentAccount,
    const char *conversation, const char *actualConversation, const char *client, const char *actualClient,
    const char *server, const char *actualServer) {
    if (!DyyinArchiveSameID(account, currentAccount) || !DyyinArchiveSameID(conversation, actualConversation)) return false;
    if (DyyinArchiveIDPresent(server) && DyyinArchiveIDPresent(actualServer) && !DyyinArchiveSameID(server, actualServer)) return false;
    return DyyinArchiveSameID(client, actualClient) || DyyinArchiveSameID(server, actualServer);
}
#endif
