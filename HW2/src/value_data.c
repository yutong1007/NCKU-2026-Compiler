//
// Created by WavJaby on 2026/3/2.
//

#include "value_data.h"

#include <string.h>

#include "compiler_util.h"

#include "object.h"

// linkedList_init / linkedList_addp / linkedList_deleteNode / linkedList_freeA / cloneStruct 用法：見 README.md §工具函式速查
bool object_ValueDataListCreate(ObjectType valueType, const ScientificNotation* count, ValueData* valueData) {
    linkedList_init(&valueData->valueList);
    valueData->valueType = valueType;
    valueData->count = (count != NULL) ? sciToInt32(count) : 1;
    // TODO: 驗證 count > 0，負數應呼叫 yyerrorf 並回傳 true
    
    // Count <= 0
    if (valueData->count <= 0) {
        // yyerrorf
        yyerrorf("所立之數須大於零\n");
        linkedList_freeA(&valueData->valueList, free);
        return true;
    }
    return false;
}

bool object_ValueDataListAdd(ValueData* valueData, const Object* obj, const YYLTYPE* tokenLoc) {
    Object* clone = cloneStruct(Object, obj);
    // TODO: 型別相容性檢查（objValueType 與 valueData->valueType 比對）
    //       AUTO 型別應在此時確定；超過 count 上限應報錯
    
    // Check length limit
    if ((int32_t)valueData->valueList.length >= valueData->count) {
        yyerrorlf("所列之值多於所立之數\n", tokenLoc);
        return true;
    }

    // Check objValueType valueData->valueType
    const ObjectType objValueType = object_getValueType(obj);
    if (valueData->valueType == OBJECT_TYPE_AUTO) {
        valueData->valueType = objValueType;
    }

    if ((obj->type == OBJECT_TYPE_I32 || obj->type == OBJECT_TYPE_I64 || obj->type == OBJECT_TYPE_F64 || obj->type == OBJECT_TYPE_NUM) && obj->value.number) {
        clone->value.number = cloneStruct(ScientificNotation, obj->value.number);
    } 
    else if (obj->type == OBJECT_TYPE_STR && obj->value.str) {
        clone->value.str = strdup(obj->value.str);
    } 
    else if (obj->type == OBJECT_TYPE_REGISTER && obj->value.symbol) {
        clone->value.symbol = symbol_clone(obj->value.symbol);
    }

    linkedList_addp(&valueData->valueList, 0, clone); // freeFlag=0：不自動 free，由 freeA(free) 統一釋放
    return false;
}

bool object_ValueDataListAddDefaults(ValueData* valueData, const YYLTYPE* tokenLoc) {
    // TODO: 根據 valueData->valueType，為剩餘空位（count - 已有元素數）補上各型別的零值
    //       使用對應的 object_create* 建值，再呼叫 object_ValueDataListAdd 加入
    
    /* Check valueData type
    linkedList_foreach(&valueData->valueList, node) {
        const Object* obj = node->value;
        const ObjectType objValueType = object_getValueType(obj);
        const bool compatible =
            valueData->valueType == objValueType ||
            (valueData->valueType == OBJECT_TYPE_NUM &&
             (objValueType == OBJECT_TYPE_NUM || ObjectType_isNumber(objValueType)));

        if (!compatible) {
            yyerrorlf("所立之屬『%s』與所賦之屬『%s』不符\n", tokenLoc,
                      objectType2str[valueData->valueType],
                      objectType2str[objValueType]);
            return true;
        }
    }
    */

    // 目前值的數量還不到宣告的數量，就一直補
    while ((int32_t)valueData->valueList.length < valueData->count) {
        Object defaultValue;

        // Differern type
        switch (valueData->valueType) {
        case OBJECT_TYPE_NUM: {
            ScientificNotation zero;

            if (chineseToArabic("零", &zero)) {
                yyerrorlf("未能建立數之預設值\n", tokenLoc);
                return true;
            }
            // 對應的 object_create* 建值
            defaultValue = object_createNumber(&zero);
            break;
        }
        case OBJECT_TYPE_BOOL:
            defaultValue = object_createBool(false);
            break;
        case OBJECT_TYPE_STR:
            defaultValue = object_createStr(strdup(""));
            break;
        case OBJECT_TYPE_ARRAY:
            defaultValue = object_createArray();
            break;
        case OBJECT_TYPE_AUTO:
            yyerrorlf("未賦初值，無由推知『元』之屬\n", tokenLoc);
            return true;
        default:
            yyerrorlf("未備『%s』之預設值\n", tokenLoc,
                      objectType2str[valueData->valueType]);
            return true;
        }

        if (object_ValueDataListAdd(valueData, &defaultValue, tokenLoc)) {
            object_free(&defaultValue);
            return true;
        }
        object_free(&defaultValue);
    }
    return false;
}

Object* object_ValueDataListPop(ValueData* valueData) {
    if (valueData->valueList.length == 0)
        return NULL;
    LinkedListNode* node = valueData->valueList.head->next;
    Object* obj = node->value;
    linkedList_deleteNode(&valueData->valueList, node);
    return obj;
}

bool object_ValueDataListFree(ValueData* valueData) {
    linkedList_freeA(&valueData->valueList, free);
    return false;
}
