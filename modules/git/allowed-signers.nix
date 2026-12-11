# One line of an SSH allowed signers file (ssh-keygen(1), ALLOWED SIGNERS) that
# trusts `key` to sign git objects as `principal`. OpenSSH reads an option value
# only in double quotes, so namespaces="git" must not be single-quoted.
{
  principal,
  key,
}: ''${principal} namespaces="git" ${key}''
