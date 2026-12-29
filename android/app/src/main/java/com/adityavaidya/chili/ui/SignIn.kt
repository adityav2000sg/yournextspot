package com.adityavaidya.chili.ui

import android.app.Activity
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.data.ApiException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.launch

private enum class SignStep { Start, Email, Code }

/**
 * The iPhone's SignInButtons, on Android: where the iPhone has Sign in with Apple (a solid white or black button),
 * Android has the emailed code; Continue with Google sits under it when it's set up. The code steps open in place.
 */
@Composable
fun SignInButtons(modifier: Modifier = Modifier) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf(SignStep.Start) }
    var email by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    fun run(block: suspend () -> Unit) {
        busy = true; error = null
        scope.launch {
            try { block() } catch (e: ApiException) { error = e.message } catch (_: GetCredentialCancellationException) {
            } catch (_: Exception) { error = "That didn't work. Try again." }
            busy = false
        }
    }

    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        AnimatedContent(step, label = "signin") { s ->
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                when (s) {
                    SignStep.Start -> {
                        // Like Sign in with Apple: white on dark, black on light.
                        val bg = if (E.dark) Color.White else Color.Black
                        val fg = if (E.dark) Color.Black else Color.White
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 52.dp).press({ step = SignStep.Email })
                                .clip(RoundedCornerShape(14.dp)).background(bg),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                        ) {
                            Icon(Icons.Filled.Mail, null, tint = fg, modifier = Modifier.size(19.dp))
                            Text("Continue with email", color = fg, style = Typo.sys(19f, FontWeight.Medium))
                        }
                        if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isNotEmpty()) {
                            val shape = RoundedCornerShape(14.dp)
                            Row(
                                Modifier.fillMaxWidth().heightIn(min = 52.dp).press({
                                    run {
                                        val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
                                        val req = GetCredentialRequest.Builder().addCredentialOption(option).build()
                                        val result = CredentialManager.create(context).getCredential(context as Activity, req)
                                        val cred = result.credential
                                        if (cred is CustomCredential && cred.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                                            store.signInWithGoogle(GoogleIdTokenCredential.createFrom(cred.data).idToken)
                                        } else throw ApiException("Google didn't send a sign-in back. Try email instead.")
                                    }
                                }).emberSurface(shape).border(1.dp, E.ink.copy(alpha = 0.15f), shape),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                            ) {
                                Text("G", color = E.ink, style = Typo.sys(20f, FontWeight.Bold))
                                Text("Continue with Google", color = E.ink, style = Typo.sys(20f, FontWeight.Medium))
                            }
                        }
                    }
                    SignStep.Email -> {
                        Field(email, { email = it.trim() }, "Your email", KeyboardType.Email)
                        EmberButton("Send me a code", Modifier.fillMaxWidth(), enabled = email.contains("@") && email.contains("."), busy = busy) {
                            run { store.startEmail(email); step = SignStep.Code }
                        }
                        TextLink("Back", Modifier.align(Alignment.CenterHorizontally), chevron = false) { step = SignStep.Start }
                    }
                    SignStep.Code -> {
                        Text("We sent a 6-digit code to $email. It lasts 10 minutes.", color = E.ink2, style = Typo.subheadline)
                        Field(code, { code = it.filter(Char::isDigit).take(6) }, "6-digit code", KeyboardType.NumberPassword)
                        EmberButton("Sign in", Modifier.fillMaxWidth(), enabled = code.length == 6, busy = busy) {
                            run { store.verifyEmail(email, code) }
                        }
                        TextLink("Use a different email", Modifier.align(Alignment.CenterHorizontally), chevron = false) { code = ""; step = SignStep.Email }
                    }
                }
            }
        }
        if (busy && step == SignStep.Start) CircularProgressIndicator(Modifier.size(22.dp).align(Alignment.CenterHorizontally), color = E.ink2, strokeWidth = 2.dp)
        if (error != null) Text(error!!, color = Ember.emberHi, style = Typo.subheadline)
    }
}

/** "I already have an account", from the first screen. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SignInSheet(onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
        Column(Modifier.padding(horizontal = 24.dp).padding(bottom = 24.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text("Welcome back.", style = display(32f, -0.8f), color = E.ink)
            Text("Sign in and your map comes straight back.", style = Typo.body, color = E.ink2)
            SignInButtons()
        }
    }
}

@Composable
fun Field(value: String, onChange: (String) -> Unit, label: String, type: KeyboardType = KeyboardType.Text, modifier: Modifier = Modifier.fillMaxWidth(), singleLine: Boolean = true, minLines: Int = 1) {
    OutlinedTextField(
        value = value, onValueChange = onChange, modifier = modifier,
        placeholder = { Text(label, color = E.ink3) },
        singleLine = singleLine, minLines = minLines,
        keyboardOptions = KeyboardOptions(keyboardType = type),
        shape = RoundedCornerShape(18.dp),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = Ember.ember, unfocusedBorderColor = E.line,
            focusedContainerColor = E.wash, unfocusedContainerColor = E.wash,
            focusedTextColor = E.ink, unfocusedTextColor = E.ink, cursorColor = Ember.ember,
        ),
    )
}
