// 项目许可见 LICENSE，第三方声明见 NOTICE。
#ifndef DYYIN_SETTINGS_POLICY_H
#define DYYIN_SETTINGS_POLICY_H

static inline int DyyinSettingsIsMainPage(int hasAccountSection, int isMainController, int isSearching) {
    return hasAccountSection || (isMainController && !isSearching);
}

#endif
