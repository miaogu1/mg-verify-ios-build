package com.miaugu.injector.engine;

/**
 * 注入进度回调，供注入器界面展示日志与状态。
 */
public interface InjectCallback {

    int STATE_NONE = 0;
    int STATE_START = 1;
    int STATE_UNPACK = 2;
    int STATE_MANIFEST = 3;
    int STATE_STUFF = 4;
    int STATE_REPACK = 5;
    int STATE_SIGN = 6;
    int STATE_DONE = 7;
    int STATE_ERROR = -1;

    /** 进度文本（一行日志） */
    void onProgress(String message);

    /** 状态变化 */
    void onState(int state);
}