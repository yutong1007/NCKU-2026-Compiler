//
// Created by WavJaby on 2026/03/26.
//

#include "for.h"

#include <WJCL/string/wjcl_string.h>

#include "lib/code_gen.h"
#include "compiler_util.h"

bool code_forLoop(Object* src) {
    if (src->type == OBJECT_TYPE_UNDEFINED)
        goto FAILED;

    compilerLog("> (for loop, count: %s)\n", object_print(src));

    // TODO: 實作 for 迴圈 IR 生成
    //   1. 推入新 scope，取得計數運算元字串（需升級到 I32）
    //   2. 依 src->type 設定 scope->u.forLoop.symbol（記錄計數器型別）
    //   3. 輸出 entry → header → phi → icmp → 條件跳轉 → body label 的完整 IR 序列
    //   完整 block 結構與各 label 命名規則見 LLVM_IR_CHEATSHEET.md §phi 節點（for 迴圈）

    // 1, 建立新的 scope (迴圈次數轉成 i32)
    ScopeData* scope = scope_pushType(SCOPE_FOR_LOOP);

    char countName[MAX_NAME_LENGTH];
    Object regCount = object_loadRegAndPromote(src, OBJECT_TYPE_I32,
                                               countName, MAX_NAME_LENGTH);
    if (regCount.type == OBJECT_TYPE_UNDEFINED) {
        scope_dump();
        goto FAILED;
    }

    // 2. 記錄計數器型別
    scope->u.forLoop.symbol = (SymbolData){.type = OBJECT_TYPE_I32};
    const int id = scope->id;

    // 3. For loop IR
    buffPrintln(&ctx->code, "");

    // Go to entry -> header -> phi -> icmp -> condition -> body
    buffPrintln(&ctx->code, "br label %%loop%d.entry", id);
    buffPrintlnS(&ctx->code, "loop%d.entry:", id);
    buffPrintln(&ctx->code, "br label %%loop%d.header", id);
    buffPrintlnS(&ctx->code, "loop%d.header:", id);

    // i = 0 / i = loop.i.next
    buffPrintln(&ctx->code, "%%loop%d.i = phi i32 [ 0, %%loop%d.entry ], [ %%loop%d.i.next, %%loop%d.update ]", id, id, id, id);
    
    // Condition : jump or exit
    buffPrintln(&ctx->code, "%%loop%d.cond = icmp slt i32 %%loop%d.i, %s", id, id, countName);
    buffPrintln(&ctx->code, "br i1 %%loop%d.cond, label %%loop%d.body, label %%loop%d.exit", id, id, id);
    buffPrintlnS(&ctx->code, "loop%d.body:", id);

    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&regCount);
    object_free(src);
    return false;    

FAILED:
    object_free(src);
    return true;
}

bool code_forLoopEnd(Object* obj) {
    // TODO: 輸出迴圈 update/exit IR，彈出 scope
    //   輸出 update label → 計數器遞增 → 跳回 header → exit label
    //   IR 指令與 label 命名規則見 LLVM_IR_CHEATSHEET.md §phi 節點（for 迴圈）

    // Current scope and LLVM
    const ScopeData* scope = scope_peek();
    const int id = scope->id;
    const char* llvmType = objectType2llvmType[scope->u.forLoop.symbol.type];

    // Body end jump to update
    buffPrintln(&ctx->code, "br label %%loop%d.update", id);
    buffPrintlnS(&ctx->code, "loop%d.update:", id);
    
    // i++
    buffPrintln(&ctx->code, "%%loop%d.i.next = add nsw %s %%loop%d.i, 1", id, llvmType, id);
    
    // Back to header
    buffPrintln(&ctx->code, "br label %%loop%d.header", id);
    buffPrintlnS(&ctx->code, "loop%d.exit:", id);
    buffPrintln(&ctx->code, "");

    // Output
    scope_dump();
    compilerLog("< (for loop end)\n");

    return false;
}
