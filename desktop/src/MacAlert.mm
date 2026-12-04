// SPDX-License-Identifier: GPL-3.0-or-later
#include "MacAlert.h"

#import <AppKit/AppKit.h>

int MacAlert::run(const QString &message, const QString &informativeText, const QStringList &buttons,
                  bool warning, int commandDIndex)
{
    @autoreleasepool {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = message.toNSString();
        alert.informativeText = informativeText.toNSString();
        alert.alertStyle = warning ? NSAlertStyleWarning : NSAlertStyleInformational;
        for (qsizetype i = 0; i < buttons.size(); ++i) {
            NSButton *button = [alert addButtonWithTitle:buttons.at(i).toNSString()];
            // ⌘D for Don't Save, as in other Mac apps.
            if (i == commandDIndex) {
                button.keyEquivalent = @"d";
                button.keyEquivalentModifierMask = NSEventModifierFlagCommand;
            }
        }
        // AppKit gives Escape to a button titled Cancel by itself.
        const NSModalResponse response = [alert runModal];
        return int(response - NSAlertFirstButtonReturn);
    }
}
