# One line of an SSH allowed signers file (ssh-keygen(1), ALLOWED SIGNERS) that
# trusts `key` to sign git objects as `principal`. OpenSSH reads an option value
# only in double quotes, so namespaces="git" must not be single-quoted. An empty
# key (a host with no signing key) gets no line, never one with an empty key.
{
  principal,
  key,
}:
if key == ""
then ""
else ''${principal} namespaces="git" ${key}''
