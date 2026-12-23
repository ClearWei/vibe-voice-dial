// Foundation-only fixtures. No real AX, workspace, launchers or event dispatch.
#import <Foundation/Foundation.h>
#include <stdio.h>

typedef NSMutableDictionary<NSString *, id> Node;
static BOOL readFailed;
static NSUInteger serial, checks, failures;
static Node *fakeProcess, *windowNode, *groupNode, *questionNode, *bodyNode, *yesNode, *noNode;
static NSMutableDictionary<NSNumber *, Node *> *windowForNode;
static id unreadableNode;

static id ax(id element, NSString *key) {
    if (!element) return nil;
    if (element == unreadableNode) {
        readFailed = YES;
        return nil;
    }
    // A side table models links to the containing window without creating cycles.
    if ([key isEqual:@"AXWindow"]) return windowForNode[element[@"nodeID"]];
    return element[key];
}

#import "../dial/MusePrompt.h"

static Node *makeNode(NSString *role) {
    Node *item = [@{@"nodeID": @(++serial), @"AXRole": role, @"AXChildren": @[]} mutableCopy];
    if (windowNode) windowForNode[item[@"nodeID"]] = windowNode;
    return item;
}

static Node *makeText(NSString *value) {
    Node *item = makeNode(@"AXStaticText");
    item[@"AXValue"] = value;
    return item;
}

static Node *makeButton(NSString *label) {
    Node *item = makeNode(@"AXButton");
    item[@"AXDescription"] = label;
    item[@"AXEnabled"] = @YES;
    return item;
}

static Node *makeGroup(void) {
    Node *item = makeNode(@"AXGroup");
    item[@"AXChildren"] = @[makeText(@"发起语音通话?"), makeText(@"Muse 将使用你的麦克风。"),
                            makeButton(@"取消"), makeButton(@"发起通话")];
    return item;
}

static void resetFixture(void) {
    readFailed = NO;
    unreadableNode = nil;
    windowNode = nil;
    windowForNode = [NSMutableDictionary dictionary];
    fakeProcess = makeNode(@"AXApplication");
    windowNode = makeNode(@"AXWindow");
    windowNode[@"AXTitle"] = @"Muse";
    groupNode = makeGroup();
    questionNode = groupNode[@"AXChildren"][0];
    bodyNode = groupNode[@"AXChildren"][1];
    noNode = groupNode[@"AXChildren"][2];
    yesNode = groupNode[@"AXChildren"][3];
    windowNode[@"AXChildren"] = @[groupNode];
    fakeProcess[@"AXFrontmost"] = @YES;
    fakeProcess[@"AXWindows"] = @[windowNode];
    fakeProcess[@"AXFocusedWindow"] = windowNode;
}

static void expectPrompt(BOOL found, const char *scenario) {
    NSArray *result = musePrompt(fakeProcess);
    BOOL ok = found ? !readFailed && result.count == 4 &&
        result[0] == windowNode && result[1] == groupNode &&
        result[2] == yesNode && result[3] == noNode : result == nil;
    checks++;
    if (!ok) {
        failures++;
        fprintf(stderr, "未通过：%s\n", scenario);
    }
}

static void appendChild(Node *item) {
    groupNode[@"AXChildren"] = [groupNode[@"AXChildren"] arrayByAddingObject:item];
}

int main(void) {
    @autoreleasepool {
        resetFixture();
        expectPrompt(YES, "半角问号且按钮顺序为取消、发起通话");
        resetFixture();
        questionNode[@"AXValue"] = @"发起语音通话？";
        expectPrompt(YES, "全角问号");
        resetFixture();
        groupNode[@"AXChildren"] = @[questionNode, bodyNode, yesNode, noNode];
        expectPrompt(YES, "按钮调换位置仍按含义返回");

        resetFixture();
        fakeProcess[@"AXFrontmost"] = @NO;
        expectPrompt(NO, "Muse 不在前台");
        resetFixture();
        [fakeProcess removeObjectForKey:@"AXFocusedWindow"];
        expectPrompt(NO, "无焦点窗口");
        resetFixture();
        fakeProcess[@"AXWindows"] = @[];
        expectPrompt(NO, "焦点窗口不在该进程的窗口列表");
        resetFixture();
        fakeProcess[@"AXFocusedWindow"] = makeNode(@"AXWindow");
        expectPrompt(NO, "焦点移至另一窗口");
        resetFixture();
        windowNode[@"AXTitle"] = @"其他助手";
        expectPrompt(NO, "标题不是 Muse");
        resetFixture();
        windowNode[@"AXRole"] = @"AXGroup";
        expectPrompt(NO, "窗口角色异常");
        resetFixture();
        windowNode[@"AXChildren"] = @[];
        expectPrompt(NO, "弹框已消失");
        resetFixture();
        windowNode[@"AXChildren"] = @[groupNode, makeGroup()];
        expectPrompt(NO, "两个独立的同文案弹框");
        resetFixture();
        groupNode[@"AXChildren"] = @[questionNode, bodyNode, noNode];
        windowNode[@"AXChildren"] = @[groupNode, yesNode];
        expectPrompt(NO, "确认键属于弹框外的页面");

        resetFixture();
        questionNode[@"AXValue"] = @"确认结束语音通话？";
        expectPrompt(NO, "提示变为挂断");
        resetFixture();
        bodyNode[@"AXValue"] = @"Muse 将使用你的麦克风。并允许录制屏幕。";
        expectPrompt(NO, "正文含额外授权");
        resetFixture();
        appendChild(makeText(@"同时允许其他操作"));
        expectPrompt(NO, "多余正文");
        resetFixture();
        appendChild(makeText(@"发起语音通话?"));
        expectPrompt(NO, "同一标题出现两次");
        resetFixture();
        groupNode[@"AXChildren"] = @[questionNode, noNode, yesNode];
        expectPrompt(NO, "缺少正文");
        resetFixture();
        groupNode[@"AXChildren"] = @[questionNode, bodyNode, yesNode];
        expectPrompt(NO, "缺少取消按钮");
        resetFixture();
        appendChild(makeButton(@"稍后"));
        expectPrompt(NO, "第三个按钮");
        resetFixture();
        appendChild(makeButton(@"发起通话"));
        expectPrompt(NO, "重复确认按钮");
        resetFixture();
        appendChild(makeButton(@"取消"));
        expectPrompt(NO, "重复取消按钮");
        resetFixture();
        yesNode[@"AXDescription"] = @"允许";
        expectPrompt(NO, "泛化授权按钮");
        resetFixture();
        yesNode[@"AXTitle"] = @"删除";
        expectPrompt(NO, "按钮标题与描述冲突");
        resetFixture();
        yesNode[@"AXEnabled"] = @NO;
        expectPrompt(NO, "发起通话禁用");
        resetFixture();
        noNode[@"AXEnabled"] = @NO;
        expectPrompt(NO, "取消禁用");
        resetFixture();
        [yesNode removeObjectForKey:@"AXEnabled"];
        expectPrompt(NO, "发起通话可用性未知");
        resetFixture();
        windowForNode[yesNode[@"nodeID"]] = makeNode(@"AXWindow");
        expectPrompt(NO, "发起通话按钮属于其他窗口");
        resetFixture();
        windowForNode[noNode[@"nodeID"]] = makeNode(@"AXWindow");
        expectPrompt(NO, "取消按钮属于其他窗口");
        resetFixture();
        [windowForNode removeObjectForKey:yesNode[@"nodeID"]];
        expectPrompt(NO, "发起通话按钮缺少窗口归属");
        resetFixture();
        [windowForNode removeObjectForKey:noNode[@"nodeID"]];
        expectPrompt(NO, "取消按钮缺少窗口归属");
        resetFixture();
        unreadableNode = bodyNode;
        expectPrompt(NO, "正文读取失败");

        printf("Muse 弹框离线检查共 %lu 项，失败 %lu 项\n",
               (unsigned long)checks, (unsigned long)failures);
        return failures ? 1 : 0;
    }
}
