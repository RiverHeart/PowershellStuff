using namespace System.Threading

class TaskOptionsAttribute : System.Attribute {
    [ApartmentState] $ApartmentState = [ApartmentState]::Unknown
}
