//
// Created by Wavjaby on 2026/3/26.
//

#include "if.h"

#include <WJCL/string/wjcl_string.h>

#include "lib/code_gen.h"
#include "compiler_util.h"


inline bool code_if(Object* src) {
    compilerLog("> (if)\n");
    // TODO: 實作 if 分支 IR 生成
    //   1. 取得條件運算元字串
    //   2. 推入新 scope，初始化 elseifCount 與 containsElse
    //   3. 輸出條件跳轉 IR，依 scope->id 命名 true/false 兩個 label
    //   4. 輸出 true label（用 buffPrintlnS）
    //   5. 清理 Object，return false
    //   if/else block 結構見 LLVM_IR_CHEATSHEET.md §if / elseif / else 結構

    // Confirm bool
    if (object_getValueType(src) != OBJECT_TYPE_BOOL) {
        yyerrorf("若之所斷須為爻\n");
        object_free(src);
        return true;
    }

    // 1. 取得條件運算元字串
    char Condition_name[MAX_NAME_LENGTH];
    Object regCond = object_nameLiteralOrLoadReg(src, Condition_name, MAX_NAME_LENGTH);
    if (regCond.type == OBJECT_TYPE_UNDEFINED) {
        object_free(src);
        return true;
    }

    // 2. 新的 scope
    IfInfo info = {.elseifCount = 0, .containsElse = false};
    ScopeData* scope = scope_pushType(SCOPE_IF_STMT);
    scope->u.ifInfo = info;

    // 3. Condition IR go to true/false label
    buffPrintln(&ctx->code, "br i1 %s, label %%if%d.true, label %%if%d.false", Condition_name, scope->id, scope->id);
    
    // 4. 輸出 true label
    buffPrintlnS(&ctx->code, "if%d.true:", scope->id);

    // 5. 清理 Object
    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&regCond);
    object_free(src); 
    return false;
}

inline bool code_elseIfLabel() {
    // TODO: 結束前一個 if/elseif 分支，準備進入下一個 elseif
    //   1. 輸出無條件跳轉到 endif label
    //   2. 輸出前一段的 false label（第一次是 if.false，之後是 elseif<n>.false）
    //   3. 更新 elseifCount
    //   label 命名規則見 LLVM_IR_CHEATSHEET.md §if / elseif / else 結構
    
    // Current scope
    const ScopeData* scope = scope_peek();
    const int id = scope->id;
    const int count = scope->u.ifInfo.elseifCount;

    // 1. 無條件跳轉到 endif label
    buffPrintln(&ctx->code, "br label %%if%d.endif", id);
    // First elseif
    if (count == 0)
        // 2. 輸出前一段的 false label
        buffPrintlnS(&ctx->code, "if%d.false:", id);
    else
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, count - 1);

    // 3. 實際更新是在 code_elseIf()
    return false;
}

inline bool code_elseIf(Object* src) {
    // TODO: 彈出當前 scope，推入同 id 的新 scope，繼續累積 elseifCount
    //   1. 從舊 scope 取出 scopeId 與 elseifCount，scope_dump()
    //   2. scope_pushId 推入同 id 的新 scope，elseifCount + 1
    //   3. 取得條件運算元字串，輸出條件跳轉 IR（true/false label 含 elseifCount）
    //   4. 輸出 elseif true label，清理 Object，return false
    
    if (object_getValueType(src) != OBJECT_TYPE_BOOL) {
        yyerrorf("或若之所斷須為爻\n");
        object_free(src);
        return true;
    }

    // 1. 舊 scope info
    ScopeData* old = scope_peek();
    const int id = old->id;
    const int oldCount = old->u.ifInfo.elseifCount;
    scope_dump();
    compilerLog("> (else if)\n");
    
    // 2. 同一個 id 開新 scope
    ScopeData* scope = scope_pushId(SCOPE_IF_STMT, id);
    scope->u.ifInfo = (IfInfo){
        .elseifCount = oldCount + 1,
        .containsElse = false
    };

    // 3. 取得條件運算元字串
    char Condition_name[MAX_NAME_LENGTH];
    Object regCond = object_nameLiteralOrLoadReg(src, Condition_name, MAX_NAME_LENGTH);
    if (regCond.type == OBJECT_TYPE_UNDEFINED) {
        object_free(src);
        return true;
    }

    // 4. 輸出 elseif true label
    buffPrintln(&ctx->code, "br i1 %s, label %%if%d.elseif%d.true, label %%if%d.elseif%d.false", Condition_name, id, oldCount, id, oldCount);
    buffPrintlnS(&ctx->code, "if%d.elseif%d.true:", id, oldCount);

    if (src->type == OBJECT_TYPE_SYMBOL)
        object_free(&regCond);
    object_free(src);
    
    return false;
}

inline bool code_else() {
    // TODO: 切換 scope 並輸出 else 的進入標籤
    //   1. 取出當前 scope 資訊後 scope_dump()
    //   2. 輸出無條件跳轉到 endif，再輸出前一段的 false label
    //   3. scope_pushId 推入同 id 的新 scope，設 containsElse=true
    //   label 命名規則同 code_elseIfLabel，見 LLVM_IR_CHEATSHEET.md
    
    // 1. Current scope info
    ScopeData* old = scope_peek();
    const int id = old->id;
    const int count = old->u.ifInfo.elseifCount;

    // 2. 無條件跳轉到 endif
    buffPrintln(&ctx->code, "br label %%if%d.endif", id);
    if (count == 0)
        // 輸出前一段的 false label
        buffPrintlnS(&ctx->code, "if%d.false:", id);
    else
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, count - 1);

    scope_dump();
    compilerLog("> (else)\n");

    // 3. scope_pushId 推入同 id 的新 scope (have else)
    ScopeData* scope = scope_pushId(SCOPE_IF_STMT, id);
    scope->u.ifInfo = (IfInfo){ .elseifCount = count, .containsElse = true};
    
    return false;
}

inline bool code_ifEnd() {
    // TODO: 根據 scope 狀態輸出 if 結尾 IR，彈出 scope
    //   三種情況各自需要不同的 label 組合（見 LLVM_IR_CHEATSHEET.md §if 結構圖）：
    //   - 有 else：本體結束後跳 endif，endif label 作為匯合點
    //   - 無 else 無 elseif：本體結束後直接落到 false label
    //   - 有 elseif 無 else：最後一個 elseif 的 false label + endif 匯合點
    //   最後 scope_dump()
    
    // Current if state
    const ScopeData* scope = scope_peek();
    const int id = scope->id;
    const int count = scope->u.ifInfo.elseifCount;
    const bool hasElse = scope->u.ifInfo.containsElse;

    // 有 else
    if (hasElse) {
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.endif:", id);
    } 
    // 無 else 無 elseif
    else if (count == 0) {
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.false:", id);
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.endif:", id);
    } 
    // 有 elseif 無 else
    else {
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.elseif%d.false:", id, count - 1);
        buffPrintln(&ctx->code, "br label %%if%d.endif", id);
        buffPrintlnS(&ctx->code, "if%d.endif:", id);
    }

    // Output
    scope_dump();
    compilerLog("< (if end)\n");
    return false;
}
