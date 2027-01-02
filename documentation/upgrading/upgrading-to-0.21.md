<!--
SPDX-FileCopyrightText: 2027 ash_typescript contributors <https://github.com/ash-project/ash_typescript/graphs/contributors>

SPDX-License-Identifier: MIT
-->

# Upgrading to v0.21

v0.21 moves the settings for how much detail RPC errors carry out of app config
and the domains, into the RPC profile that an endpoint runs with. They are all
off by default, so an app turns them on where it wants them, usually in
development. Over HTTP, an action that raises is now answered with an error
status, usually 500, instead of 200.

It requires `ash_rpc` 0.5 (0.20 used 0.2) and Ash 3.43.3 or later, which fixes
several security advisories. Since Ash 3.43, keysets sorted by private or
policy-protected fields no longer contain those values; set Ash's
`:keyset_signing_secret` config to have keysets encrypted instead.

## Checklist

1. Create your own RPC profile with the development switch, use it in your RPC
   controllers and channels, and name it on the manifest module
   ([Your own RPC profile](#your-own-rpc-profile)).
2. Remove `config :ash_typescript, policies:` and the domain option
   `show_raised_errors?`, and rename `show_raised_errors?/1` in profiles you
   already have ([Removed settings](#removed-settings)).
3. Check code that reads an error's `message`, `details.hint`,
   `details.suggestion` or `details.expected`, and error handlers that drop
   errors they don't recognise ([Error responses](#error-responses)).
4. Regenerate the client and deploy it together with the server. Check
   `afterRequest` hooks that take a `null` result to mean any failed request,
   retry logic, `customFetch` functions, hand-written clients, and tests of an
   action that raises ([Crashes are answered with 500](#crashes-are-answered-with-500)).
5. Check that your app's error reporting logs what typed controllers raise
   ([Typed controllers](#typed-controllers)).

## Your own RPC profile

Nothing breaks without this step, but errors then tell you as little in
development as they tell clients in production. New installs get this profile
from `mix igniter.install ash_typescript`:

```elixir
# lib/my_app/rpc_profile.ex
defmodule MyApp.RpcProfile do
  use AshTypescript.RpcProfile

  # Only on in config/dev.exs
  @debug_errors? Application.compile_env(:my_app, :rpc_debug_errors?, false)

  @impl AshRpc.Profile
  def show_error_details?, do: @debug_errors?

  @impl AshRpc.Profile
  def show_policy_breakdowns?, do: @debug_errors?

  @impl AshRpc.Profile
  def show_raised_errors?, do: @debug_errors?
end

# config/dev.exs
config :my_app, rpc_debug_errors?: true
```

Name it on the manifest module, where typed queries find it, and pass it in
place of `AshTypescript.RpcProfile` everywhere else:

```elixir
# lib/my_app/ash_typescript_manifest.ex
use AshTypescript.Manifest, otp_app: :my_app, rpc_profile: MyApp.RpcProfile

# RPC controller
def run(conn, _params), do: AshRpc.Plug.run(conn, MyApp.RpcProfile)
def validate(conn, _params), do: AshRpc.Plug.validate(conn, MyApp.RpcProfile)

# RPC channel
use AshRpc.Channel, profile: MyApp.RpcProfile
```

An app can have several profiles, such as one for the public endpoint and one
for an admin endpoint that always shows details. Each has its own settings, and
each controller or channel names the one it runs with. The manifest module takes
one, the default for typed queries; `run_typed_query/4`'s `profile:` option
picks another.

What each callback adds is in
[Showing Error Details in Development](../guides/error-handling.md#showing-error-details-in-development).

## Removed settings

### `config :ash_typescript, policies:` is no longer read

```elixir
# Before
config :ash_typescript, policies: [show_policy_breakdowns?: true]
```

Remove it, and return `true` from `show_policy_breakdowns?/0` in the profile of
each endpoint that should send breakdowns. The manifest module warns at compile
time while the key is set. Without the callback, `forbidden` errors say
`"forbidden"`.

### The domain option `show_raised_errors?` is removed

```elixir
# Before
typescript_rpc do
  show_raised_errors? true
end
```

A domain that still sets it doesn't compile (``undefined function
show_raised_errors?/1``). Remove it, and use
`show_raised_errors?/0` in the profile, which applies to every domain the
endpoint serves. `error_handler` stays a domain option.

The setting also does less: it only changes errors whose details are otherwise
withheld (`internal_error`). Before, it also replaced the `type` of errors such
as `required` and `forbidden` and emptied their `fields` and `vars`, so client
code that checks them behaved differently in development and production.

### `show_raised_errors?/1` in a profile is now `show_raised_errors?/0`

It no longer gets the domain. A profile that only defines
`show_raised_errors?/1` isn't asked: with `use AshRpc.Profile` the setting is
then `false`, and one with only `@behaviour AshRpc.Profile` must define
`show_raised_errors?/0`. A profile that delegates every callback to
`AshTypescript.RpcProfile` by hand can `use AshTypescript.RpcProfile` instead.

## Error responses

### Text for developers isn't sent by default

Unless `show_error_details?/0` in the endpoint's profile returns `true`:

- `details.hint`, `details.suggestion` and `details.expected` are left out of
  every error, also of those from your own `AshRpc.Error` implementations.
  Other `details`, such as `details.allowedFields`, stay.
- Some of Ash's own messages are replaced with a fixed one: an
  `InvalidAttribute` or `InvalidArgument` without a message of its own says
  `"%{field} is invalid"`, and others say `"Not found"`, `"Invalid changes"`,
  `"Invalid primary key"`, `"Invalid pagination"`, `"Invalid keyset"` or
  `"Invalid token"`. Messages your validations set are sent as before.

This changes no error's `type`, `fields` or `path`. Match on `type`, not on
`message`.

### Messages no longer name resource modules

Whatever the profile returns:

- `tenant_required` says `"Tenant required"`.
- A create, update or destroy without a tenant is `tenant_required`, no longer
  `invalid_changes`.
- `forbidden_field` says `"Forbidden field %{field}"`, with the field's client
  name in `vars.field`.

### Error handlers get the exceptions an action raises

An exception raised by an action skipped the domain's `error_handler` and the
resource's `handle_rpc_error/2`. Both now get it, a plain exception as an
`internal_error`. If your handler returns `nil` for errors it doesn't
recognise, let this type through, or clients get a failure with an empty
`errors` list. See
[Custom Error Handlers](../guides/error-handling.md#custom-error-handlers).

## Crashes are answered with 500

`AshRpc.Plug` sent its response with 200, also when an action raised. An
exception is now answered with its `Plug.Exception.status/1`: 500, unless it
declares another, such as the 404 `ash_phoenix` gives a record that wasn't
found. The body is still an RPC failure, for a plain exception an
`internal_error` with an `errorId`, and the exception still reaches Phoenix and
your error reporting. Errors an action returns, `{:error, "boom"}` included, are
still sent with 200. Channels and `AshRpc.run_action/4` have no status, so this
doesn't affect them.

- **Regenerate the client.** The new one returns the errors in such a body. A
  client generated by 0.20 reports a crash as a `network_error` without an
  `errorId`.
- **`afterRequest` hooks** get the failure as their `result`. It is `null` only
  when a non-2xx response isn't an RPC response, such as a proxy's error page.
  For any non-2xx response, check `response.ok`.
- **Retry logic** that retries on `network_error` doesn't retry a crash, which
  is an `internal_error`, as it was in 0.20.
- **`customFetch`** must resolve to a real `Response`, also for a non-2xx
  status: the client reads its body from a `clone()`.
- **Hand-written clients** should read the body whatever the status.
- **Tests** of a controller action that raises can use Phoenix's
  `assert_error_sent 500, fn -> post(conn, "/rpc/run", params) end`, which
  failed when the response had status 200.

## Typed controllers

Their config keys are unchanged, and clients get the same status and body when a
route handler raises.

- **A route handler that raises** (status 500 or higher) now has its exception
  reraised once the response is sent, so Phoenix, `Plug.ErrorHandler` and error
  trackers see it. ash_typescript no longer logs it itself; the web server or
  your error reporting does. Tests that read the 500 response of a typed
  controller need `assert_error_sent`.
- **A handler that doesn't return a `%Plug.Conn{}`** raises the same way, after
  the 500 is sent.
- **An argument whose type returns an exception as its error** says
  `"is invalid"`, with only the field in `vars`. The exception's message is sent only with
  `typed_controller_show_raised_errors: true`.

See [Error Responses](../guides/typed-controllers.md#error-responses).
