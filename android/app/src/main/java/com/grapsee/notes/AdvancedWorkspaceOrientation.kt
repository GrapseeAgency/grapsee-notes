package com.grapsee.notes

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext

private tailrec fun Context.workspaceActivity():Activity? = when(this){
    is Activity->this
    is ContextWrapper->if(baseContext===this)null else baseContext.workspaceActivity()
    else->null
}

/**
 * Install once beside the existing drawing route, not in every page. Android
 * may recreate the Activity during orientation; remember the original
 * request and restore only on true exit (not configuration destruction).
 * Return the observed configuration, never claim that a denied request rotated.
 */
@Composable internal fun AdvancedWorkspaceOrientationEffect(active:Boolean):Boolean {
    val context=LocalContext.current
    val activity=remember(context){context.workspaceActivity()}
    var priorRequest by rememberSaveable{mutableIntStateOf(Int.MIN_VALUE)}
    val latestPrior by rememberUpdatedState(priorRequest)
    LaunchedEffect(activity,active){
        val target=activity?:return@LaunchedEffect
        if(active){
            if(priorRequest==Int.MIN_VALUE)priorRequest=target.requestedOrientation
            if(target.requestedOrientation!=ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE){
                runCatching{target.requestedOrientation=ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE}
            }
        }else if(priorRequest!=Int.MIN_VALUE){
            val restore=priorRequest
            priorRequest=Int.MIN_VALUE
            runCatching{target.requestedOrientation=restore}
        }
    }
    DisposableEffect(activity){
        onDispose{
            if(activity!=null&&!activity.isChangingConfigurations&&!activity.isFinishing&&latestPrior!=Int.MIN_VALUE){
                runCatching{activity.requestedOrientation=latestPrior}
            }
        }
    }
    return LocalConfiguration.current.orientation==Configuration.ORIENTATION_LANDSCAPE
}
