package com.beatbox.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.beatbox.data.MaintenanceCheck
import com.beatbox.data.MaintenanceState
import kotlinx.coroutines.launch

@Composable
internal fun TvMaintenanceOverlay(state: MaintenanceState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lastError by MaintenanceCheck.lastError.collectAsState()
    var checking by remember { mutableStateOf(false) }
    var checkedActive by remember { mutableStateOf(false) }
    val buttonFocus = remember { FocusRequester() }

    LaunchedEffect(Unit) {
        runCatching { buttonFocus.requestFocus() }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(TvColors.Background)
            .focusable()
            .padding(horizontal = TvSafe.Horizontal, vertical = TvSafe.Vertical),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 560.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(24.dp))
                .background(TvColors.Surface)
                .padding(horizontal = 36.dp, vertical = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0xFF4A1D24))
                    .padding(horizontal = 14.dp, vertical = 6.dp),
            ) {
                Text(
                    text = "MAINTENANCE MODE ON",
                    color = Color(0xFFFFB4B4),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                )
            }
            Spacer(Modifier.height(20.dp))
            Text(
                text = state.title.ifBlank { "Under Maintenance" },
                color = TvColors.Text,
                fontSize = 28.sp,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(12.dp))
            Text(
                text = state.message.ifBlank { "BeatBox is currently undergoing maintenance. We will be back shortly." },
                color = TvColors.TextDim,
                fontSize = 16.sp,
                textAlign = TextAlign.Center,
            )
            if (state.reopenAt.isNotBlank()) {
                Spacer(Modifier.height(12.dp))
                Text(
                    text = "Expected back: ${state.reopenAt}",
                    color = TvColors.Accent,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    textAlign = TextAlign.Center,
                )
            }
            val statusNote = lastError ?: if (checkedActive) "Maintenance mode is still active." else null
            if (statusNote != null) {
                Spacer(Modifier.height(12.dp))
                Text(
                    text = statusNote,
                    color = if (lastError != null) Color(0xFFFFB4B4) else TvColors.TextDim,
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center,
                )
            }
            Spacer(Modifier.height(24.dp))
            Button(
                modifier = Modifier.focusRequester(buttonFocus),
                enabled = !checking,
                colors = ButtonDefaults.buttonColors(
                    containerColor = TvColors.Accent,
                    contentColor = TvColors.OnAccent,
                ),
                onClick = {
                    checking = true
                    checkedActive = false
                    scope.launch {
                        val next = MaintenanceCheck.refresh(context)
                        checking = false
                        checkedActive = next.enabled && MaintenanceCheck.lastError.value == null
                    }
                },
            ) {
                if (checking) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        strokeWidth = 2.dp,
                        color = TvColors.OnAccent,
                    )
                } else {
                    Text("Check again", fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}
